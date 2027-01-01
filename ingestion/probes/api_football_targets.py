"""Probe targets (plain Python, not a data file). League IDs are NOT hard-coded: leagues are discovered from the provider catalogue
by name, so nothing here is a guess about IDs. Regexes select candidates; max_leagues bounds the request budget."""

TARGETS = {
  "seasons_per_league": 2,
  "queries": {
    "world": {
      "params": {
        "country": "World"
      }
    },
    "turkey": {
      "params": {
        "country": "Turkey"
      }
    },
    "s_u17": {
      "params": {
        "search": "U17"
      }
    },
    "s_u18": {
      "params": {
        "search": "U18"
      }
    },
    "s_u19": {
      "params": {
        "search": "U19"
      }
    },
    "s_u21": {
      "params": {
        "search": "U21"
      }
    },
    "s_u23": {
      "params": {
        "search": "U23"
      }
    },
    "s_youth": {
      "params": {
        "search": "Youth"
      }
    },
    "s_junior": {
      "params": {
        "search": "Junior"
      }
    }
  },
  "youth_regex": "(?<![A-Za-z0-9])(U-?(1[5-9]|2[0-3])|Under[- ]?(1[5-9]|2[0-3])|Youth|Junior|Juvenil|Primavera|Gen[cç])",
  "groups": [
    {
      "id": "uefa_youth_league",
      "label": "UEFA Youth League",
      "queries": [
        "world"
      ],
      "name_regex": "Youth League",
      "countries": [
        "World"
      ],
      "max_leagues": 1
    },
    {
      "id": "international_youth",
      "label": "U17/U19/U20/U21 uluslararasi turnuvalar",
      "queries": [
        "world"
      ],
      "countries": [
        "World"
      ],
      "max_leagues": 6
    },
    {
      "id": "turkey_youth",
      "label": "Turkiye genclik ligleri",
      "queries": [
        "turkey"
      ],
      "countries": [
        "Turkey"
      ],
      "max_leagues": 4
    },
    {
      "id": "europe_youth_domestic",
      "label": "Avrupa onemli genclik ligleri",
      "queries": [
        "s_u17",
        "s_u18",
        "s_u19",
        "s_u21",
        "s_u23",
        "s_youth",
        "s_junior"
      ],
      "countries": [
        "England",
        "Germany",
        "Spain",
        "Italy",
        "France",
        "Netherlands",
        "Belgium",
        "Portugal",
        "Austria",
        "Switzerland",
        "Scotland",
        "Denmark",
        "Sweden",
        "Norway",
        "Croatia",
        "Serbia",
        "Poland",
        "Czech-Republic"
      ],
      "max_leagues": 8
    }
  ]
}
