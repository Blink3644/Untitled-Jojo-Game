# Stand Roster v1 (60)

Data for `docs/stand-awakening.md`. Profile rules, matching and calibration are defined there.

Verified by simulation at the 10-point budget (30,000 random builds per era): every Stand has a legal 10-point archetype build that clearly wins it in its home era; every Part 3 Stand wins about 1.4 to 3.6% of random Part 3 builds; every Part 4 Stand wins about 0.9 to 3.5% of random Part 4 builds (exact numbers vary slightly by random seed); every cross-era Stand is reachable. Calibration factors below are for the full roster and must be re-tuned for smaller pools. Each Stand's 10-point archetype build (used by the canon check) is in `docs/reference/trait_sim/best_builds_th2.json`.

The reference simulation (Python) is in `docs/reference/trait_sim/`. Port its logic to GDScript; don't ship the Python.

| Stand | Era | Weights | Calibration |
| --- | --- | --- | --- |
| Star Platinum | Part 3 | Resolve 3, Stoicism 3, Protector 2, Composure 2, Courage 1 | 0.800 |
| Magician's Red | Part 3 | Passion 3, Righteousness 3, Honor 1 | 0.877 |
| Hierophant Green | Part 3 | Cunning 3, Patience 2, Ingenuity 2, Loyalty 1, Detachment 1 | 0.889 |
| Silver Chariot | Part 3 | Honor 3, Pride 2, Passion 2, Fury 1, Recklessness 1 | 0.914 |
| The World | Part 3 | Pride 3, Dominance 3, Ambition 2, Manipulation 2, Detachment 1 | 0.953 |
| Hermit Purple | Part 3 | Curiosity 3, Ingenuity 3, Recklessness 2, Cunning 1 | 0.901 |
| The Fool | Part 3 | Greed 2, Courage 2, Pride 2, Detachment 2 | 1.007 |
| Tower of Gray | Part 3 | Obsession 3, Cunning 1 | 1.200 |
| Dark Blue Moon | Part 3 | Deception 3, Composure 2, Patience 1 | 1.008 |
| Strength | Part 3 | Desire 3, Dominance 2, Obsession 1 | 0.913 |
| Ebony Devil | Part 3 | Fury 3, Obsession 3, Patience 1 | 1.154 |
| Yellow Temperance | Part 3 | Pride 2, Deception 2, Fear 2, Greed 1 | 0.980 |
| Hanged Man | Part 3 | Detachment 3, Cunning 2, Desire 1, Manipulation 1 | 1.020 |
| Emperor | Part 3 | Fear 3, Deception 2, Ingenuity 1, Ambition 1 | 0.951 |
| Empress | Part 3 | Deception 3, Manipulation 2, Desire 1 | 1.200 |
| Wheel of Fortune | Part 3 | Fury 2, Pride 2, Recklessness 2, Dominance 1 | 1.000 |
| Justice | Part 3 | Manipulation 3, Loyalty 2, Fury 1 | 1.200 |
| Lovers | Part 3 | Manipulation 2, Fear 3, Pride 2 | 0.957 |
| Sun | Part 3 | Detachment 3, Restraint 2 | 1.110 |
| Death 13 | Part 3 | Manipulation 3, Pride 2, Paranoia 1 | 1.080 |
| Judgement | Part 3 | Greed 3, Deception 2, Manipulation 1 | 1.200 |
| High Priestess | Part 3 | Deception 2, Ingenuity 2, Patience 1 | 1.136 |
| Geb | Part 3 | Loyalty 3, Courage 2, Composure 2 | 1.037 |
| Khnum | Part 3 | Deception 2, Fear 2, Loyalty 2 | 1.067 |
| Tohth | Part 3 | Fear 3, Paranoia 2, Loyalty 1 | 1.000 |
| Anubis | Part 3 | Obsession 3, Fury 2, Dominance 1 | 1.170 |
| Bastet | Part 3 | Loyalty 3, Cunning 2, Ingenuity 1 | 1.046 |
| Sethan | Part 3 | Dominance 3, Pride 2, Fear 1 | 1.071 |
| Osiris | Part 3 | Greed 3, Composure 2, Cunning 2 | 0.976 |
| Horus | Part 3 | Loyalty 2, Fury 2, Detachment 2 | 1.174 |
| Atum | Part 3 | Ingenuity 2, Greed 2, Curiosity 1 | 1.086 |
| Cream | Part 3 | Loyalty 3, Obsession 2, Fury 2 | 1.171 |
| Crazy Diamond | Part 4 | Compassion 3, Healer's Heart 3, Fury 2, Loyalty 1, Courage 1 | 0.850 |
| Killer Queen | Part 4 | Desire 3, Restraint 3, Paranoia 1, Deception 1 | 0.942 |
| The Hand | Part 4 | Recklessness 3, Loyalty 2, Fury 1 | 1.112 |
| Echoes | Part 4 | Courage 3, Fear 2, Resolve 2, Loyalty 1 | 0.902 |
| Heaven's Door | Part 4 | Curiosity 3, Artistry 3, Pride 2 | 0.942 |
| Pearl Jam | Part 4 | Healer's Heart 3, Artistry 2, Compassion 1 | 1.017 |
| Love Deluxe | Part 4 | Obsession 3, Desire 2, Paranoia 1 | 1.029 |
| Harvest | Part 4 | Greed 3, Ingenuity 2, Curiosity 1 | 1.148 |
| Bad Company | Part 4 | Ambition 3, Vision 2, Loyalty 1 | 0.874 |
| Red Hot Chili Pepper | Part 4 | Recklessness 2, Pride 2, Ambition 2, Artistry 1 | 0.917 |
| Surface | Part 4 | Deception 2, Artistry 2, Manipulation 1 | 1.200 |
| Achtung Baby | Part 4 | Curiosity 2, Fear 2, Recklessness 2 | 0.876 |
| Highway Star | Part 4 | Greed 3, Fear 1, Recklessness 1 | 1.191 |
| Cinderella | Part 4 | Artistry 3, Compassion 2, Desire 1 | 0.980 |
| Enigma | Part 4 | Paranoia 3, Patience 2, Curiosity 1 | 1.187 |
| Super Fly | Part 4 | Fear 2, Restraint 2, Detachment 2 | 0.984 |
| Boy II Man | Part 4 | Artistry 2, Greed 2, Pride 1 | 1.139 |
| Atom Heart Father | Part 4 | Loyalty 3, Paranoia 2, Compassion 1 | 1.076 |
| The Lock | Part 4 | Manipulation 3, Greed 2 | 1.200 |
| Aqua Necklace | Part 4 | Desire 2, Detachment 2, Fury 1, Obsession 1 | 0.967 |
| Earth Wind and Fire | Part 4 | Vision 2, Curiosity 2, Composure 1, Artistry 1 | 0.871 |
| Cheap Trick | Part 4 | Manipulation 2, Paranoia 2, Deception 2 | 1.172 |
| Gold Experience | Part 5 | Vision 3, Ambition 2, Resolve 2, Compassion 1 | 0.893 |
| Sticky Fingers | Part 5 | Righteousness 2, Loyalty 2, Resolve 2, Protector 1 | 0.921 |
| King Crimson | Part 5 | Paranoia 3, Dominance 2, Deception 2 | 1.200 |
| Stone Free | Part 6 | Courage 2, Fury 2, Loyalty 2, Resolve 1 | 1.092 |
| Tusk | Part 7 | Obsession 2, Resolve 2, Courage 2 | 0.943 |
| D4C | Part 7 | Righteousness 2, Ambition 2, Vision 2 | 0.990 |
