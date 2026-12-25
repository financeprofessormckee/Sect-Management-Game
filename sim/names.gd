extends RefCounted
## PLACEHOLDER names. Elder names, noble houses and disciple names are stand-ins until
## the design doc settles them. Place names come from the doc's first pass.

const SECT_NAME := "Abbey of Blauquell"
const PROVINCE := "Margraviate of Nebelmark"
const LENDER := "Silberkessel Guild-Abbey"

const MASTER := "Sect Master (you)"

## Elder placeholders by hall.
const ELDERS := {
	"martial": "Elder Hartmut",
	"alchemy": "Elder Isolde",
	"garden": "Elder Gerlinde of House Aster",
	"forging": "Elder Wendelin",
	"outer": "Elder Rupert",
}

const HOUSES := ["House Aster", "House Birke", "House Corvin", "House Dornach"]

const GIVEN := [
	"Adelheid", "Albrecht", "Anselm", "Benno", "Berthold", "Brunhild", "Clemens", "Dietrich",
	"Ebba", "Egon", "Elke", "Emmerich", "Friedel", "Gisela", "Gottfried", "Hedwig", "Heinrich",
	"Hildegard", "Ida", "Irmgard", "Jost", "Konrad", "Kunigunde", "Liudger", "Lothar", "Margarete",
	"Mechthild", "Notker", "Otto", "Ottilie", "Radulf", "Reinhild", "Sieglinde", "Swanhild",
	"Theodo", "Ulrich", "Uta", "Volkmar", "Walburga", "Wigbert", "Wolfram", "Zita",
]

const SURNAMES := [
	"Ambacher", "Brenner", "Dorn", "Eschen", "Falk", "Gerber", "Hagen", "Holler", "Imhof",
	"Kessler", "Linde", "Mauer", "Moser", "Oberle", "Pfister", "Quell", "Reuter", "Sattler",
	"Schmid", "Stein", "Tanner", "Vogt", "Wagner", "Weiss", "Zimmer",
]


static func disciple_name(rng: RandomNumberGenerator, house: String) -> String:
	var given: String = GIVEN[rng.randi_range(0, GIVEN.size() - 1)]
	if house != "":
		return "%s of %s" % [given, house]
	return "%s %s" % [given, SURNAMES[rng.randi_range(0, SURNAMES.size() - 1)]]
