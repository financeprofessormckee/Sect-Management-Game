extends RefCounted
## Balance constants. Every tunable number lives here so a retune touches one file.
## Index 0..4 is the realm: Novitiate, Pneuma Gathering, Lapis Formation, Homunculus,
## Transfiguration. Stages 0..3 follow the canonical hours: Prime, Terce, Sext, None.

const REALMS := ["Novitiate", "Pneuma Gathering", "Lapis Formation", "Homunculus", "Transfiguration"]
const REALM_XIANXIA := ["Foundation", "Qi Condensation", "Core Formation", "Nascent Soul", "Soul Transformation"]
const STAGES := ["Prime", "Terce", "Sext", "None"]  # early, middle, late, peak
const STAGE_PLAIN := ["early", "middle", "late", "peak"]
const STAGE_LABEL := ["Prime (early)", "Terce (middle)", "Sext (late)", "None (peak)"]

const LIFESPAN := [120, 200, 500, 1000, 2000]
## One realm up is worth about 3.5 people below.
const POWER_BASE := 3.5
const STAGE_POWER := 0.15

## Progress needed per stage step, in "talent-1.0 years without resources".
const STAGE_REQ := [8.0, 12.0, 30.0, 75.0, 200.0]
## Years a disciple must sit at peak before a breakthrough attempt.
const MIN_PEAK_YEARS := [1, 2, 4, 8, 15]
## Base chance to break through from realm r to r+1.
const BREAK_CHANCE := [0.45, 0.40, 0.25, 0.12, 0.0]
const SPONSOR_BONUS := 0.20
const SELF_FUNDED_FACTOR := 0.60
## On failure: share of failures that kill, and share that injure (rest lose progress).
const FAIL_DEATH := [0.05, 0.10, 0.15, 0.20, 0.25]
const FAIL_INJURY := [0.35, 0.40, 0.45, 0.45, 0.45]
const RETRY_COOLDOWN := 2
## Stones the sect pays to sponsor one attempt from realm r (pills plus seclusion on the vein).
const SPONSOR_COST := [12, 60, 300, 1500, 0]

## Full yearly cultivation ration in stones by realm. Absorbed stones leave circulation.
const RATION := [4.0, 15.0, 60.0, 240.0, 960.0]
const RATION_WEIGHT := 0.6  # progress multiplier gained at a full ration
const RATION_CAP := 1.5     # extra ration beyond this many full rations does nothing

## Pills bought at the Treasure Pavilion, priced in stone value by realm.
const PILL_VALUE := [2.0, 8.0, 30.0, 120.0, 480.0]
const PILL_BOOST := 0.5
const OFFICIAL_RATE := 10.0  # contribution points per spirit stone

## Contribution-point scale by realm (higher realms do bigger work and pay bigger dues).
const CP_SCALE := [1.0, 3.0, 9.0, 27.0, 81.0]
## Stones the sect earns per disciple-year of missions, by realm, before Martial support.
const MISSION_STONES := [3.0, 16.0, 70.0, 280.0, 1000.0]
## The province only has so much work. Mission income saturates toward this cap; more
## territory (next milestone) is what raises it.
const MISSION_CAP := 4000.0
## Novitiates who give up each year and go home: the churn at the bottom.
const NOVITIATE_ATTRITION := 0.04
const MISSION_DEATH :=[0.004, 0.006, 0.004, 0.002, 0.0]

## Base income in stones per year.
const VEIN_BASE := 1500.0
const LAND_TAX_BASE := 1200.0
const TITHE_RATE := 0.10
const RECRUIT_COST := 10.0

## Halls, in display order.
const HALLS := ["martial", "alchemy", "garden", "forging", "outer"]
const HALL_NAMES := {
	"martial": "Martial Hall",
	"alchemy": "Alchemy Hall",
	"garden": "Spirit Garden",
	"forging": "Forging and Formations",
	"outer": "Outer Affairs",
}
## What each hall honestly needs at the starting sect size (scaled by headcount power later).
const HALL_NEED := {"martial": 400.0, "alchemy": 600.0, "garden": 300.0, "forging": 400.0, "outer": 250.0}

## Hall production.
const ALCHEMY_MULT := 3.0
const GARDEN_MULT := 2.0
const RETURNS_EXP := 0.9
const PILL_SALE_SHARE := 0.4   # share of pills the Alchemy Hall sells for stones
const HERB_SALE_PRICE := 0.3
const FORGE_FORMATION_SHARE := 0.6
const FORMATION_PER_STONE := 1.0 / 60.0
const FORMATION_DECAY := 0.05
const FORMATION_START := 60.0
const ARTIFACT_MULT := 1.5
const FORMATION_BOOK_VALUE := 30.0  # stones per formation point on the balance sheet

## Pavilion stock loses value each year (pills spoil, manuals date).
const PAVILION_SPOIL := 0.08

## Debt and pensions.
const LOAN_RATE := 0.08
const EMERGENCY_RATE := 0.15
const DISCOUNT_RATE := 0.05  # for valuing very long pensions on the balance sheet

## Elder behaviour.
const SAT_BASE := 55.0       # where an elder settles if you neither please nor cross them
const SAT_REACTION := 2.5    # how far one year's reaction moves that resting point
const SAT_SPEED := 0.35      # share of the gap closed each year
const GRUDGE_WEIGHT := 0.5
const COMPLIANCE_FLOOR := 0.55
const DEPUTY_FACTOR := 0.7
const AUDIT_SAT_COST := 8.0
const GRUDGE_DECAY := 0.05
const NO_CONFIDENCE_SAT := 25.0

## Disciple behaviour.
const DISCIPLE_SAT_TARGET := 60.0
const DISCIPLE_SAT_DRIFT := 0.25
const BLACK_MARKET_MOOD := 3.0
const UNPAID_DUES_MOOD := 3.0
const NO_PILL_MOOD := 2.0
const DEFECT_SAT := 25.0
const DEFECT_CHANCE := 0.15

## The Margrave's Tournament: one ring for each of the three lower realms.
const TOURNEY_EVERY := 4                    # held in years 4, 8, 12 and so on
const TOURNEY_PRIZE := [60.0, 150.0, 400.0]
const TOURNEY_RENOWN := [1.0, 2.0, 4.0]
const TOURNEY_TRAIN_MAX := 0.4              # the most that training can add to a champion
const TOURNEY_TRAIN_STONES := 400.0         # stones that buy about two thirds of that
const TOURNEY_EDGE := 4.0                   # how far strength decides a bout; 0 would be a coin toss
const TOURNEY_RIVAL_FORM := [2.0, 1.9, 1.7] # a usual rival champion, in talent times stage
const TOURNEY_RIVAL_SPREAD := 0.15
const TOURNEY_RIVAL_GROWTH := 0.25          # how far a rival's growing power shows in the ring
const TOURNEY_DUELLIST := 1.15              # the raiders' edge, one against one
const TOURNEY_INJURY := 0.15                # chance that a lost bout injures our champion
const TOURNEY_INJURY_YEARS := [1, 2]
const TOURNEY_PRIDE := 3.0                  # mood a won ring gives everyone of that realm
const TOURNEY_GLORY := 4.0                  # satisfaction each ring gives the Martial elder
const TOURNEY_SHAME := 3.0                  # and what coming home with nothing costs
const TOURNEY_FAVOUR := 3.0                 # what sending the well-born is worth to either faction
const TOURNEY_ODDS_RUNS := 400              # rings played to work out the chances shown
const RENOWN_FADE := 0.08                   # share of the sect's renown that fades each year
const RENOWN_TALENT := 0.015                # talent each point of renown adds to new recruits
const RENOWN_TALENT_MAX := 0.15

## The province (large build, milestone 1+). The Margraviate of Nebelmark is a map of
## named sites; the sect's seat plus holdings it develops, wilds it can claim, and
## rival-owned sites. Owned territory raises the mission cap and feeds rent, herbs and ore
## into the economy, which is what lets a growing sect escape the debt spiral.
const PROVINCE_WIDTH := 1000.0   # map width, world units
const PROVINCE_HEIGHT := 700.0   # map height

## Yield per "yield-point" (tier x level x integrity) of a developed sect site.
const PROVINCE_RENT := 60.0          # spirit stones a year of rent and tithe
const PROVINCE_MISSION_PER_YIELD := 0.06  # each yield-point lifts the mission cap this fraction
const PROVINCE_HERB_PER_YIELD := 0.4      # herb value fed to the Alchemy Hall
const PROVINCE_ORE_PER_YIELD := 0.4       # ore value fed to the Forging Hall
const PROVINCE_ORE_PER_STONE := 1.0       # ore value into forge work, stone for stone

## Developing a wild claims it; upgrading a holding deepens it. Cost in stones, rising with
## the site's richness and with each extra level.
const PROVINCE_DEV_BASE := 250.0   # base cost to bring a poor wild to a level-1 holding
const PROVINCE_DEV_TIER := 120.0   # richer wilds cost more to break
const PROVINCE_DEV_STEP := 0.4     # each further level costs this fraction more of the base

## Exploration (milestone 2). Sending disciples into an unclaimed border wild costs stones
## and, on a success, either charts a hidden remote wild (bringing it within reach) or
## uncovers a new resource site the sect can claim.
const PROVINCE_EXPLORE_COST := 150.0   # stones an expedition into one border wild costs
const PROVINCE_FIND_CHANCE := 0.7      # chance an expedition turns up something notable
const PROVINCE_REVEAL_SHARE := 0.5     # of successes, this share charts a remote wild vs. a find

## Rivals (large build, milestone 3). Five rival sects act on their own aim once a year:
## the raiders damage holdings, the developers and expansionists take ground, the
## prestige-seekers build renown, and the courtly ones shift their stance toward the sect.
## They never touch the sect's treasury, so the ledger still ties out.
const RIVAL_RAID_DMG := 0.35         # integrity a raid strips from the holding it hits
const RIVAL_RAID_SEIZE := 0.12       # at or below this integrity a raid can seize the holding
const RIVAL_RAID_DEFENSE := 0.45     # how far the sect's share of power blunts a raid
const RIVAL_DEVELOP_GAIN := 0.03     # power a rival gains when it develops, expands or raids
const RIVAL_PRESTIGE_GAIN := 0.6     # prestige a year from the prestige aim
const RIVAL_QUIET_CHANCE := 0.5      # a quiet aim (develop/prestige/court) reports each year
