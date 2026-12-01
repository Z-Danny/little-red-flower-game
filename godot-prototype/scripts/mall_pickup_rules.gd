extends RefCounted

const PATH := "res://data/mall_pickup.json"
const FIND_DESK := "find_desk"
const CONTACT := "contact"
const VERIFY := "verify"
const HANDOFF := "handoff"
const DONE := "done"

var content: Dictionary
var variant: Dictionary
var phase := FIND_DESK
var notice := ""
var evidence: Array
var selected_evidence := ""
var matched_evidence: Array[String] = []
var check_index := 0
var feedback_open := false
var _resume_notice := ""

func _init(config: Dictionary) -> void:
	content = config
	variant = content["scenario"]
	evidence = content["evidence"].duplicate()
	evidence.shuffle()
	notice = content["task"]

static func is_valid(config: Dictionary) -> bool:
	if not _has_text(config, [
		"title", "play_type", "opening", "task", "result", "summary", "desk_message", "handoff_prompt",
		"handoff_before_desk", "handoff_before_contact", "handoff_before_verification", "handoff_wrong", "handoff_done",
	]):
		return false
	var spots: Variant = config.get("spot_feedback")
	var feedback: Variant = config.get("contact_feedback")
	if not spots is Dictionary or not _has_text(spots, ["exit", "shop"]):
		return false
	if not feedback is Dictionary or not _has_text(feedback, ["provided_number", "leave"]):
		return false
	var options: Variant = config.get("contact_options")
	if not _matches_ids(options, ["known_family", "provided_number", "leave"], ["label"]):
		return false
	var scenario: Variant = config.get("scenario")
	if not scenario is Dictionary or not _has_text(scenario, ["caller_message"]) or scenario.get("verified_id") != "left":
		return false
	if not _matches_ids(scenario.get("claimants"), ["left", "right"], ["name", "line"]):
		return false
	return _valid_evidence(config)

static func _valid_evidence(config: Dictionary) -> bool:
	var cards: Variant = config.get("evidence")
	if not _matches_ids(cards, ["family_person", "family_meeting", "staff_person", "staff_meeting", "blue_person", "blue_meeting"], ["source", "text"]):
		return false
	var checks: Variant = config.get("checks")
	if not _matches_ids(checks, ["person", "meeting"], ["prompt", "feedback", "wrong"]):
		return false
	var topics := ["person", "meeting"]
	for index in topics.size():
		var topic: String = topics[index]
		var check: Dictionary = checks[index]
		if check["id"] != topic or check.get("solution") != ["family_" + topic, "staff_" + topic]:
			return false
	return true

static func _has_text(record: Dictionary, keys: Array[String]) -> bool:
	for key: String in keys:
		var value: Variant = record.get(key)
		if not value is String or value.strip_edges().is_empty():
			return false
	return true

static func _matches_ids(records: Variant, ids: Array[String], required_text: Array[String]) -> bool:
	if not records is Array or records.size() != ids.size():
		return false
	var expected := ids.duplicate()
	for record: Variant in records:
		if not record is Dictionary or not expected.has(record.get("id")) or not _has_text(record, required_text):
			return false
		expected.erase(record["id"])
	return true

func is_done() -> bool:
	return phase == DONE

func act(action: String, id: String = "") -> String:
	if feedback_open:
		if action == "dismiss":
			feedback_open = false
			notice = _resume_notice
			return "dismissed"
		return "ignored"
	if is_done():
		return "ignored"
	match action:
		"desk":
			if phase == FIND_DESK:
				phase = CONTACT
				notice = content["desk_message"]
				return "correct"
		"spot":
			if phase == FIND_DESK and content["spot_feedback"].has(id):
				return _wrong(content["spot_feedback"][id])
		"claimant":
			for claimant: Dictionary in variant["claimants"]:
				if claimant["id"] == id:
					notice = claimant["line"]
					return "info"
		"contact":
			if phase == CONTACT:
				return _contact(id)
		"evidence":
			if phase == VERIFY:
				return _check_evidence(id)
		"handoff":
			if id in ["left", "right"]:
				return _handoff(id)
	return "ignored"

func _contact(id: String) -> String:
	if id == "known_family":
		phase = VERIFY
		notice = variant["caller_message"]
		return "correct"
	if content["contact_feedback"].has(id):
		return _wrong(content["contact_feedback"][id])
	return "ignored"

func _check_evidence(id: String) -> String:
	var card := _card(id)
	if card.is_empty() or matched_evidence.has(id):
		return "ignored"
	var check: Dictionary = content["checks"][check_index]
	var solution: Array = check["solution"]
	if not solution.has(id):
		selected_evidence = ""
		return _wrong(str(card.get("wrong", check["wrong"])))
	if selected_evidence.is_empty():
		selected_evidence = id
		return "selected"
	var previous := selected_evidence
	selected_evidence = ""
	if id == previous:
		return "deselected"
	matched_evidence.append(previous)
	matched_evidence.append(id)
	check_index += 1
	notice = check["feedback"]
	if check_index == content["checks"].size():
		phase = HANDOFF
	return "correct"

func _card(id: String) -> Dictionary:
	for card: Dictionary in evidence:
		if card["id"] == id:
			return card
	return {}

func _handoff(id: String) -> String:
	match phase:
		FIND_DESK:
			return _wrong(content["handoff_before_desk"])
		CONTACT:
			return _wrong(content["handoff_before_contact"])
		VERIFY:
			return _wrong(content["handoff_before_verification"])
	if id != variant["verified_id"]:
		return _wrong(content["handoff_wrong"])
	phase = DONE
	notice = content["handoff_done"]
	return "finished"

func _wrong(message: String) -> String:
	_resume_notice = notice
	notice = message
	feedback_open = true
	return "wrong"
