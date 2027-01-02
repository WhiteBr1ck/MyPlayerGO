package scrape

import (
	"slices"
	"strings"
)

// Policy overrides global scraping configuration for one file key (for
// example, the independent scraping strategy of a local media library).
type Policy struct {
	// Mode:
	//   ""            : inherit global scraping settings
	//   "local_only"  : read local NFO and artwork only; never hit the network
	//   "local_first" : prefer local NFO/artwork, fall back online if missing
	//   "online"      : allow online scraping (local NFO/artwork still applies)
	//   "off"         : disable scraping completely
	Mode string
	// ForceKind constrains guessed kind to "movie" or "tv" when non-empty.
	ForceKind string
	// PreferAnime promotes Bangumi ahead of other providers unless Providers
	// explicitly specifies a custom order.
	PreferAnime bool
	// NFOOnline overrides Config.NFOOnline when non-nil.
	NFOOnline *bool
	// Providers overrides Config.Providers when RestrictProviders is true or
	// len(Providers) > 0.
	Providers         []string
	RestrictProviders bool
	// OwnSources filters and orders Config.Own by source ID when non-empty or
	// when RestrictOwnSources is true.
	OwnSources         []string
	RestrictOwnSources bool
	// Language overrides Config.Language when non-empty.
	Language string
}

// PolicyResolver resolves the per-file Policy for a "<server>|<path>" key.
type PolicyResolver func(key string) Policy

func (sc *Scraper) policyFor(key string) Policy {
	if sc.PolicyFor == nil {
		return Policy{}
	}
	return sc.PolicyFor(key)
}

func (sc *Scraper) configFor(p Policy) Config {
	c := sc.config()
	if lang := strings.TrimSpace(p.Language); lang != "" {
		c.Language = lang
	}
	if p.NFOOnline != nil {
		c.NFOOnline = *p.NFOOnline
	}
	if p.Mode == "local_only" {
		c.NFOOnline = false
	}
	if p.RestrictProviders {
		if len(p.Providers) == 0 {
			c.Providers = []string{}
		} else {
			c.Providers = normProviders(p.Providers)
		}
	} else if len(p.Providers) > 0 {
		c.Providers = normProviders(p.Providers)
	}
	if p.RestrictOwnSources || len(p.OwnSources) > 0 {
		byID := make(map[string]OwnSource, len(c.Own))
		for _, o := range c.Own {
			byID[o.ID] = o
		}
		filtered := make([]OwnSource, 0, len(p.OwnSources))
		for _, id := range p.OwnSources {
			if o, ok := byID[id]; ok {
				filtered = append(filtered, o)
			}
		}
		c.Own = filtered
	}
	return c
}

func applyPolicyGuess(g *Guess, p Policy) {
	if p.ForceKind == "movie" || p.ForceKind == "tv" {
		g.Kind = p.ForceKind
		g.KindSure = true
	}
}

func sortSourcesWithPolicy(ps []provider, g Guess, fileName string, p Policy) []provider {
	if len(p.Providers) > 0 {
		return ps
	}
	ordered := sortSources(ps, g, fileName)
	if p.PreferAnime {
		if bi := slices.IndexFunc(ordered, func(x provider) bool { return x.id() == "bangumi" }); bi > 0 {
			bgm := ordered[bi]
			ordered = slices.Insert(slices.Delete(slices.Clone(ordered), bi, bi+1), 0, bgm)
		}
	}
	return ordered
}
