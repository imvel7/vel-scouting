"""PitchAPI probe targets (plain Python, not a data file: the repo guard forbids tracked .json data files).

Nothing here is a league list: leagues come from the live catalogue (GET /v1/leagues). These patterns only decide which catalogue entries are
CANDIDATES for a youth competition. A name match is never proof: the catalogue has no age-group field, so every candidate stays 'unverified'.
"""

TARGETS = {
    "budget_default": 300,
    "reserve_remaining": 100,          # stop when the provider reports this many requests left for the day
    "seasons_per_league": 2,           # free plan documents: current season and the one before it
    "candidate_patterns": [
        ["age_group", "(?<![A-Za-z0-9])U-?(1[5-9]|2[0-3])(?![0-9])|Under[- ]?(1[5-9]|2[0-3])(?![0-9])"],
        ["youth_keyword", "Youth|Academy|Junior|Juvenil|Gen[cç]"],
        ["reserve_or_development", "Reserve|Next Pro"],
    ],
    "priority_country_codes": ["TR"],  # Turkey first
}
