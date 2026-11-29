extends ColorRect

signal closed
signal construction_requested

const Painted = preload("res://scripts/painted_chrome.gd")

func _ready() -> void:
	Painted.action(%Build)
	Painted.action(%Close)
	%Build.pressed.connect(construction_requested.emit)
	%Close.pressed.connect(closed.emit)

func setup_construction(state: Dictionary, art: Texture2D = null) -> void:
	var title: String = state.get("title", "岛屿")
	var stage: int = state.get("stage", 0)
	var stage_count: int = state.get("stage_count", 0)
	var stage_title: String = state.get("stage_title", "")
	var next_title: String = state.get("next_title", "")
	var facility: String = state.get("facility", "")
	var can_build: bool = state.get("can_build", false)
	%Title.text = "%s建设" % title
	if facility.is_empty():
		%Stage.text = "%s   %d / %d" % ["待建设" if stage_title.is_empty() else stage_title, stage, stage_count]
	else:
		%Stage.text = "%s  %s" % [facility, "待建设" if stage == 0 else "%d级" % stage]
	%Stage.visible = stage_count > 0
	%FacilityArt.texture = art
	%FacilityArt.visible = art != null and stage_count > 0
	%Build.disabled = not can_build
	%Build.visible = not next_title.is_empty()
	if stage_count == 0:
		%Requirement.text = "本岛暂无可建设的设施。"
	elif next_title.is_empty():
		%Requirement.text = "本岛设施已全部建成。" if facility.is_empty() else "%s已升至满级。" % facility
	else:
		var cost: int = state.get("next_cost", 0)
		var available: int = state.get("flowers_available", 0)
		%Requirement.text = "需要 %d 朵小红花\n当前可用 %d 朵" % [cost, available]
		if facility.is_empty():
			%Build.text = "建设%s" % next_title
		else:
			%Requirement.text = "%s\n%s" % [next_title if stage == 0 else "新增%s" % next_title, %Requirement.text]
			%Build.text = "建设至1级" if stage == 0 else "升至%d级" % (stage + 1)
	%Status.text = str(state.get("status", ""))
	if can_build and %Build.visible:
		%Build.grab_focus()
	else:
		%Close.grab_focus()

func _gui_input(event: InputEvent) -> void:
	var released := false
	if event is InputEventMouseButton:
		released = event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	elif event is InputEventScreenTouch:
		released = not event.pressed and not event.canceled
	if released and not $Card.get_rect().has_point(event.position):
		accept_event()
		closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()
