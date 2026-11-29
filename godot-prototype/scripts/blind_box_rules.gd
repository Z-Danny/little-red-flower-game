extends RefCounted

enum Phase { SUPPLIES, CHOICE, REVEAL, WON, FAILED }

const START_MONEY := 20
const REQUIRED_PRICES := { "pencil": 3, "notebook": 5 }
const DIRECT_PRICE := 10
const BOX_PRICE := 6
const TARGET_VARIANT := 0
const VARIANT_COUNT := 3

var money := START_MONEY
var purchased: Dictionary = {}
var phase := Phase.SUPPLIES
var purchase_method := ""
var opened_variant := -1

func buy_supply(id: String) -> bool:
	if phase != Phase.SUPPLIES or not REQUIRED_PRICES.has(id) or purchased.has(id):
		return false
	var price: int = REQUIRED_PRICES[id]
	if money < price:
		return false
	money -= price
	purchased[id] = true
	if purchased.size() == REQUIRED_PRICES.size():
		phase = Phase.CHOICE
	return true

func buy_direct() -> bool:
	if phase != Phase.CHOICE or money < DIRECT_PRICE:
		return false
	money -= DIRECT_PRICE
	purchase_method = "direct"
	phase = Phase.WON
	return true

func buy_box() -> bool:
	if phase != Phase.CHOICE or money < BOX_PRICE:
		return false
	money -= BOX_PRICE
	purchase_method = "box"
	phase = Phase.REVEAL
	return true

func reveal_box(variant: int) -> bool:
	if phase != Phase.REVEAL or variant < 0 or variant >= VARIANT_COUNT:
		return false
	opened_variant = variant
	phase = Phase.WON if variant == TARGET_VARIANT else Phase.FAILED
	return true

func restart() -> void:
	money = START_MONEY
	purchased.clear()
	phase = Phase.SUPPLIES
	purchase_method = ""
	opened_variant = -1
