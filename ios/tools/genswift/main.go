// Command genswift writes the Swift side of the backend's interface: a
// struct for every type the methods of service.AppAPI take or return, an
// async function for every method, and a constant for every event.
//
//	go run . ../../backend ../../App/Core/Backend/API.generated.swift
package main

import (
	"bytes"
	"fmt"
	"go/ast"
	"go/token"
	"go/types"
	"os"
	"reflect"
	"regexp"
	"strings"

	"golang.org/x/tools/go/packages"
)

const (
	root    = "github.com/WhiteBr1ck/MyPlayerGO"
	service = root + "/internal/service"
)

// skip are methods the iOS app has no use for: windows, the desktop's
// updater and tray, mpv's own functions, the debugging aids.
var skip = regexp.MustCompile(`^(SetMainWindow|SetInstance|ShowMainWindow|ShowPlayer|CloseFrameThumbs|PlayerPopup.*|PlayerWindow.*|PlayerSetInsets|PlayerGetWindowState|PlayerCaptionTheme|SetCaptionDark|SetTheme|NotifyThemeUpdated|Nvidia.*|Enhance.*|Mpv.*|Hdr.*|BDJ.*|Update(Download|Install|Apply)|DataDir.*|GetPlayers|PlayerCommand|Agent.*|DownloadReveal|DownloadsOpenDir|TidyDrives|HostInit|HostOpen|StartAccountSync|StartServerChecks|ResetServerStatus|TicketCopyPNG|RevealInExplorer|PlayerThumbnail.*|PlayMedia|StopMpv|GetMpvSnapshot|PlayerScreenshot.*|Drive.*|Plugin.*|ProbeMedia)$`)

var (
	named = map[*types.TypeName]string{}
	order []*types.TypeName
	names = map[string]bool{"Result": true, "Error": true}
)

func main() {
	fset := token.NewFileSet()
	pkgs, err := packages.Load(&packages.Config{
		Mode: packages.NeedName | packages.NeedTypes | packages.NeedSyntax | packages.NeedTypesInfo | packages.NeedImports | packages.NeedDeps,
		Dir:  os.Args[1], Fset: fset,
		Env: append(os.Environ(), "GOOS=ios", "GOARCH=arm64", "CGO_ENABLED=1"),
	}, service)
	if err != nil {
		panic(err)
	}
	if packages.PrintErrors(pkgs) > 0 {
		os.Exit(1)
	}
	p := pkgs[0]
	docs := map[string]string{}
	for _, f := range p.Syntax {
		for _, d := range f.Decls {
			if fd, ok := d.(*ast.FuncDecl); ok && fd.Recv != nil {
				docs[fd.Name.Name] = strings.TrimSpace(fd.Doc.Text())
			}
		}
	}

	var funcs bytes.Buffer
	api := types.NewPointer(p.Types.Scope().Lookup("AppAPI").Type())
	ms := types.NewMethodSet(api)
	for i := range ms.Len() {
		fn := ms.At(i).Obj().(*types.Func)
		if !fn.Exported() || skip.MatchString(fn.Name()) {
			continue
		}
		writeFunc(&funcs, fn, docs[fn.Name()])
	}

	var events bytes.Buffer
	scope := p.Types.Scope()
	for _, n := range scope.Names() {
		v, ok := scope.Lookup(n).(*types.Var)
		if !ok || !v.Exported() || !strings.HasSuffix(n, "Event") {
			continue
		}
		ptr, ok := v.Type().(*types.Pointer)
		if !ok {
			continue
		}
		ev, ok := ptr.Elem().(*types.Named)
		if !ok || ev.TypeArgs().Len() != 1 {
			continue
		}
		name := eventName(p, n)
		if name == "" || regexp.MustCompile(`^(Agent|Update|MpvState|PlayerWindow|FileDropped)`).MatchString(n) {
			continue
		}
		fmt.Fprintf(&events, "    static let %s = BackendEvent<%s>(%q)\n", lower(strings.TrimSuffix(n, "Event")), swift(ev.TypeArgs().At(0)), name)
	}

	var out bytes.Buffer
	out.WriteString("// Written by ios/tools/genswift from the backend's Go types. Don't edit:\n// run ios/scripts/gen-api.sh.\n\nimport Foundation\n\nnonisolated enum API {}\n\nnonisolated extension API {\n")
	for i := 0; i < len(order); i++ { // grows while structs are written
		writeStruct(&out, order[i])
	}
	out.WriteString("}\n\nnonisolated extension API {\n    enum Events {}\n}\n\nnonisolated extension API.Events {\n")
	out.Write(events.Bytes())
	out.WriteString("}\n\n// MARK: - Calls\n\nnonisolated extension Backend {\n")
	out.Write(funcs.Bytes())
	out.WriteString("}\n")
	if err := os.WriteFile(os.Args[2], out.Bytes(), 0o644); err != nil {
		panic(err)
	}
	fmt.Printf("%d types, %d events\n", len(order), bytes.Count(events.Bytes(), []byte("\n")))
}

func eventName(p *packages.Package, name string) string {
	for _, f := range p.Syntax {
		for _, d := range f.Decls {
			g, ok := d.(*ast.GenDecl)
			if !ok {
				continue
			}
			for _, s := range g.Specs {
				vs, ok := s.(*ast.ValueSpec)
				if !ok {
					continue
				}
				for i, n := range vs.Names {
					if n.Name != name || i >= len(vs.Values) {
						continue
					}
					if c, ok := vs.Values[i].(*ast.CallExpr); ok && len(c.Args) == 1 {
						if l, ok := c.Args[0].(*ast.BasicLit); ok {
							return strings.Trim(l.Value, `"`)
						}
					}
				}
			}
		}
	}
	return ""
}

func writeFunc(w *bytes.Buffer, fn *types.Func, doc string) {
	sig := fn.Type().(*types.Signature)
	var params, args []string
	for i := range sig.Params().Len() {
		v := sig.Params().At(i)
		if strings.Contains(v.Type().String(), "mygo.") || strings.Contains(v.Type().String(), "context.") {
			return
		}
		n := v.Name()
		label := n
		if n == "" || n == "_" {
			n, label = fmt.Sprintf("arg%d", i), "_"
		}
		if i == 0 {
			label = "_"
		}
		n = safe(n)
		if label == "_" {
			params = append(params, "_ "+n+": "+swift(v.Type()))
		} else {
			params = append(params, n+": "+swift(v.Type()))
		}
		args = append(args, n)
	}
	ret := ""
	for i := range sig.Results().Len() {
		t := sig.Results().At(i).Type()
		if t.String() == "error" {
			continue
		}
		ret = swift(t)
	}
	for _, l := range strings.Split(doc, "\n") {
		if l != "" {
			fmt.Fprintf(w, "    /// %s\n", l)
		}
	}
	list := "[]"
	if len(args) > 0 {
		list = "[" + strings.Join(args, ", ") + "]"
	}
	if ret == "" {
		fmt.Fprintf(w, "    func %s(%s) async throws { try await run(%q, %s) }\n\n", lower(fn.Name()), strings.Join(params, ", "), fn.Name(), list)
		return
	}
	fmt.Fprintf(w, "    @discardableResult func %s(%s) async throws -> %s { try await call(%q, %s) }\n\n", lower(fn.Name()), strings.Join(params, ", "), ret, fn.Name(), list)
}

var keywords = map[string]bool{"default": true, "in": true, "protocol": true, "extension": true, "class": true, "struct": true, "case": true, "switch": true, "for": true, "is": true, "as": true, "self": true, "where": true, "repeat": true, "operator": true, "func": true, "var": true, "let": true, "import": true, "internal": true, "public": true, "private": true, "static": true, "return": true, "guard": true, "if": true, "else": true, "do": true, "try": true, "true": true, "false": true, "nil": true, "init": true, "enum": true, "subscript": true}

func safe(n string) string {
	if keywords[n] {
		return "`" + n + "`"
	}
	return n
}

func lower(n string) string {
	r := []rune(n)
	i := 0
	for i < len(r) && r[i] >= 'A' && r[i] <= 'Z' {
		i++
	}
	if i > 1 && i < len(r) {
		i--
	}
	return safe(strings.ToLower(string(r[:i])) + string(r[i:]))
}

func upper(n string) string { return strings.ToUpper(n[:1]) + n[1:] }

// swift is t's Swift type.
func swift(t types.Type) string {
	switch t := t.(type) {
	case *types.Alias:
		return swift(types.Unalias(t))
	case *types.Basic:
		switch {
		case t.Info()&types.IsBoolean != 0:
			return "Bool"
		case t.Info()&types.IsInteger != 0:
			return "Int"
		case t.Info()&types.IsFloat != 0:
			return "Double"
		case t.Info()&types.IsString != 0:
			return "String"
		}
	case *types.Pointer:
		return swift(t.Elem()) + "?"
	case *types.Slice:
		if b, ok := t.Elem().(*types.Basic); ok && b.Kind() == types.Byte {
			return "String"
		}
		return "[" + swift(t.Elem()) + "]"
	case *types.Array:
		return "[" + swift(t.Elem()) + "]"
	case *types.Map:
		return "[String: " + swift(t.Elem()) + "]"
	case *types.Interface:
		return "JSONValue"
	case *types.Named:
		full := t.Obj().Pkg().Path() + "." + t.Obj().Name()
		if full == "encoding/json.RawMessage" || full == "encoding/json/jsontext.Value" {
			return "JSONValue"
		}
		if full == "time.Time" {
			return "String"
		}
		if _, ok := t.Underlying().(*types.Struct); !ok {
			return swift(t.Underlying())
		}
		return "API." + nameOf(t.Obj())
	}
	panic("no Swift type for " + t.String())
}

func nameOf(o *types.TypeName) string {
	if n, ok := named[o]; ok {
		return n
	}
	n := upper(o.Name())
	if names[n] {
		n = upper(o.Pkg().Name()) + n
	}
	names[n] = true
	named[o] = n
	order = append(order, o)
	return n
}

type field struct{ name, typ, def string }

func fields(s *types.Struct) []field {
	var out []field
	for i := range s.NumFields() {
		f := s.Field(i)
		tag := reflect.StructTag(s.Tag(i)).Get("json")
		name, _, _ := strings.Cut(tag, ",")
		if f.Embedded() && name == "" {
			t := f.Type()
			if p, ok := t.(*types.Pointer); ok {
				t = p.Elem()
			}
			if st, ok := t.Underlying().(*types.Struct); ok {
				out = append(out, fields(st)...)
				continue
			}
		}
		if !f.Exported() || name == "-" {
			continue
		}
		if name == "" {
			name = f.Name()
		}
		typ := swift(f.Type())
		def := ""
		switch {
		case strings.HasSuffix(typ, "?"):
			def = "nil"
		case typ == "Bool":
			def = "false"
		case typ == "Int", typ == "Double":
			def = "0"
		case typ == "String":
			def = `""`
		case typ == "JSONValue":
			def = ".null"
		case strings.HasPrefix(typ, "[String: "):
			def = "[:]"
		case strings.HasPrefix(typ, "["):
			def = "[]"
		default:
			def = typ + "()"
		}
		out = append(out, field{name, typ, def})
	}
	return out
}

func writeStruct(w *bytes.Buffer, o *types.TypeName) {
	fs := fields(o.Type().Underlying().(*types.Struct))
	seen := map[string]bool{}
	id := ""
	var list []field
	for _, f := range fs {
		if seen[f.name] {
			continue
		}
		seen[f.name] = true
		if f.name == "id" && (f.typ == "String" || f.typ == "Int") {
			id = ", Identifiable"
		}
		list = append(list, f)
	}
	fmt.Fprintf(w, "    /// %s.%s\n    struct %s: Codable, Hashable, Sendable%s {\n", o.Pkg().Name(), o.Name(), named[o], id)
	for _, f := range list {
		fmt.Fprintf(w, "        var %s: %s = %s\n", safe(f.name), f.typ, f.def)
	}
	w.WriteString("\n        init() {}\n")
	if len(list) > 0 {
		w.WriteString("\n        init(from decoder: Decoder) throws {\n            let from = try decoder.container(keyedBy: CodingKeys.self)\n")
		for _, f := range list {
			t := strings.TrimSuffix(f.typ, "?")
			n := safe(f.name)
			if strings.HasSuffix(f.typ, "?") {
				fmt.Fprintf(w, "            self.%s = try from.decodeIfPresent(%s.self, forKey: .%s)\n", n, t, n)
			} else {
				fmt.Fprintf(w, "            self.%s = try from.decodeIfPresent(%s.self, forKey: .%s) ?? %s\n", n, t, n, f.def)
			}
		}
		w.WriteString("        }\n")
	}
	w.WriteString("    }\n\n")
}
