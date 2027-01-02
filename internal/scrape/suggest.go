package scrape

import (
	"context"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Suggest lists candidates for a file the way automatic matching sees it:
// both of its titles, its year and kind, every enabled source; best
// first. It is the match picker's first search. The user's own sources are
// asked as in automatic matching: for a number, or when nothing was found.
func (sc *Scraper) Suggest(ctx context.Context, key, fileName string) (Guess, []Candidate, error) {
	pol := sc.policyFor(key)
	g := sc.guessBeside(key, fileName, time.Time{})
	applyPolicyGuess(&g, pol)
	if g.Title == "" && g.AltTitle == "" {
		return g, nil, nil
	}
	c := sc.configFor(pol)
	ps, err := sc.sources(c)
	if err != nil && len(c.Own) == 0 {
		return g, nil, err
	}
	ps = sortSourcesWithPolicy(ps, g, fileName, pol)
	number, asked := "", len(c.Own) == 0
	if !asked {
		if n, sure := fileNumber(key, fileName); sure || len(ps) == 0 {
			number, asked = n, true
			for _, o := range sc.ownSources(c) {
				ps = append(ps, o)
			}
		}
	}
	var queries []string
	for _, t := range []string{g.Title, g.AltTitle} {
		if t = strings.TrimSpace(t); t != "" && !containsFold(queries, t) {
			queries = append(queries, t)
		}
	}
	res := make([][]*cand, len(ps))
	errs := make([]error, len(ps))
	var wg sync.WaitGroup
	for i, p := range ps {
		wg.Add(1)
		go func() {
			defer wg.Done()
			kind := ""
			if g.KindSure || p.id() == "itunes" { // iTunes is slow: one kind
				kind = g.Kind
			}
			year := g.Year
			if !p.honorsYear() {
				year = 0
			}
			byID := map[string]*cand{}
			for qi, q := range queries {
				if qi > 0 && p.id() == "itunes" {
					break
				}
				var cs []*cand
				var err error
				if o, ok := p.(*own); ok && number != "" {
					if qi > 0 {
						break
					}
					cs, err = o.find(ctx, "", number, number)
				} else {
					cs, err = p.search(ctx, kind, q, year)
				}
				if err != nil {
					if len(byID) == 0 {
						errs[i] = err
					}
					return
				}
				if len(cs) == 0 && year > 0 {
					cs, _ = p.search(ctx, kind, q, 0)
				}
				nq := string(normTitle(q))
				for j, c := range cs {
					k := c.Kind + "/" + strconv.Itoa(c.ID)
					cd, ok := byID[k]
					if !ok {
						cd = c
						byID[k] = cd
						res[i] = append(res[i], cd)
					}
					if j == 0 {
						cd.firstFor[nq] = true
					}
				}
			}
		}()
	}
	wg.Wait()
	var all []*cand
	var firstErr error
	for i := range ps {
		if errs[i] != nil && firstErr == nil {
			firstErr = errs[i]
		}
		all = append(all, res[i]...)
	}
	if len(all) == 0 {
		if firstErr == nil && !asked {
			var owns []provider
			for _, o := range sc.ownSources(c) {
				owns = append(owns, o)
			}
			kind := ""
			if g.KindSure {
				kind = g.Kind
			}
			cs, err := searchIn(ctx, owns, firstNonEmpty(g.Title, g.AltTitle), g.Year, kind)
			return g, cs, err
		}
		return g, nil, firstErr
	}
	scoreAll(g, all)
	if number != "" { // the entry with that number, whatever its title
		sort.SliceStable(all, func(i, j int) bool { return sameNumber(all[i].number, number) && !sameNumber(all[j].number, number) })
	}
	out := make([]Candidate, len(all))
	for i, c := range all {
		out[i] = c.Candidate
	}
	return g, out, nil
}
