extends SceneTree

const Player = preload("res://scenes/scene_actions.tscn")
const Model = preload("res://scripts/scene_actions_rules.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const PLAYGROUND := "campus-playground-check-v1"
const STAIRS := "campus-stairs-check-v1"
const CONTENT := [
	["res://data/scene_actions.json", "res://data/scene_actions_skin.json"],
	["res://data/scene_actions_extra.json", "res://data/scene_actions_extra_skin.json"],
]
var _failures := 0
var _finish_count := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var invalid := Model.new({"items": [{"id": "x", "needs": ["y"]}, {"id": "y", "needs": ["x"]}]})
	_check(not invalid.remaining_dependencies_valid(), "cycles are rejected")
	await _run_playground_intro()
	var level_count := 0
	for pair: Array in CONTENT:
		var levels: Dictionary = Catalog.read_json(pair[0]).levels
		var visuals: Dictionary = Catalog.read_json(pair[1]).levels
		_check(levels.size() == visuals.size(), "every rule has a matching skin")
		level_count += levels.size()
		for id: String in levels:
			await _run_level(id, pair, levels[id].get("items", []), visuals[id].has("intro"))
			if id == STAIRS and levels[id].has("wrong_choice_limit"):
				await _run_stairs_lives(pair)
	_check(_finish_count == level_count, "one win signal per scene")
	if _failures == 0:
		print("PASS: %d scenic levels, intros, story branches, touch inspections, touch dragging, tap-to-place, wrong recovery, lives, dependency, unique completion" % level_count)
	quit(_failures)

func _run_playground_intro() -> void:
	var player := Player.instantiate()
	player.configure({"id": PLAYGROUND, "title": "等一声口令", "muted": true})
	root.add_child(player)
	await process_frame
	var video: VideoStreamPlayer = player._intro_video
	_check(is_instance_valid(video) and video.is_playing(), "playground video starts on entry")
	if not is_instance_valid(video):
		player.queue_free()
		return
	var duration := video.get_stream_length()
	_check(absf(duration - 12.0) < 0.1, "the opening holds the revised running shot in a 12-second cut")
	_check(not is_instance_valid(player._intro_play_button), "opening begins without a sound gate")
	_check(not is_instance_valid(player._story_motion), "warmup motion waits for the opening")
	_check(not player._board.visible and not player._brief.visible, "intro hides the practice and its instructions")
	_check(player._footer.size.y == 83.0, "the opening has a compact independent subtitle strip")
	_check(player._background.texture.resource_path == player._skin.background, "opening starts on the class lineup poster")
	_tap_story_action(player, 0)
	_check(player._story_beat == "warmup" and player._elapsed == 0.0, "intro blocks story input and elapsed time")

	var captions: Array = player._skin.intro.captions
	var initial_caption: String = player._notice.text
	_check(captions.size() >= 2 and initial_caption == captions[0].text, "opening video starts with a footer caption")
	player._set_pause(true)
	var paused_at := video.stream_position
	await create_timer(0.15).timeout
	_check(is_equal_approx(video.stream_position, paused_at), "pausing freezes the opening video")
	_check(player._notice.text == initial_caption, "pause keeps the current caption")
	player._set_pause(false)
	await create_timer(0.15).timeout
	_check(video.stream_position > paused_at, "resuming advances the opening video")

	video.speed_scale = 4.0
	var caption_changed := false
	var practice_stayed_hidden := true
	var timeout := create_timer(8.0)
	while is_instance_valid(player._intro_video) and timeout.time_left > 0.0:
		caption_changed = caption_changed or player._notice.text != initial_caption
		practice_stayed_hidden = practice_stayed_hidden and not player._board.visible and player._elapsed == 0.0
		await process_frame
	_check(caption_changed, "video playback advances the footer captions")
	_check(practice_stayed_hidden, "practice stays hidden and its clock stays frozen throughout playback")
	_check(not is_instance_valid(player._intro_layer) and player._story_panel.is_visible_in_tree() and not player._brief.visible, "natural completion reveals the story actions")
	_check(player._background.texture.resource_path == player._skin.story.warmup.art, "opening hands off to the warmup decision")
	await create_timer(0.1).timeout
	_check(player._elapsed > 0.0, "practice time starts after the intro")
	var warmup_motion: VideoStreamPlayer = player._story_motion
	_check(is_instance_valid(warmup_motion) and warmup_motion.is_playing() and warmup_motion.loop, "the warmup scene loops independently")
	if is_instance_valid(warmup_motion):
		player._set_pause(true)
		var stopped_at := warmup_motion.stream_position
		await create_timer(0.15).timeout
		_check(is_equal_approx(warmup_motion.stream_position, stopped_at), "pause freezes the warmup stretch")
		player._set_pause(false)
		await create_timer(0.15).timeout
		_check(warmup_motion.stream_position > stopped_at, "resume continues the stretch")
		_tap_story_action(player, 0)
		_check(player._story_beat == "crossing" and not is_instance_valid(player._story_motion), "changing scenes stops the warmup motion")
	player.queue_free()
	await process_frame

	var reduced := Player.instantiate()
	reduced.configure({"id": PLAYGROUND, "reduced_motion": true})
	root.add_child(reduced)
	await process_frame
	_check(not is_instance_valid(reduced._intro_layer) and reduced._story_panel.is_visible_in_tree(), "reduced motion opens the story immediately")
	_check(not is_instance_valid(reduced._story_motion), "reduced motion uses the still warmup art")
	reduced.queue_free()
	await process_frame

func _run_level(id: String, pair: Array, actions: Array, has_intro: bool) -> void:
	var player := Player.instantiate()
	player.configure({"id": id, "title": "安全练习", "content_path": pair[0], "skin_path": pair[1]})
	player.finished.connect(func(won: bool, elapsed: float) -> void:
		_check(won and elapsed >= 0.0, "win emits elapsed time")
		_finish_count += 1
	)
	root.add_child(player)
	await process_frame
	if not is_instance_valid(player._board):
		_check(false, "scene opens: " + id)
		player.queue_free()
		return
	if has_intro:
		_check(is_instance_valid(player._intro_layer) and (id == STAIRS or not player._board.visible), "intro visible: " + id)
		if id == STAIRS and is_instance_valid(player._intro_clip):
			_check(player._board.visible and player._brief.visible and not player._can_act(), "framed clip keeps the stairs visible and pauses interaction")
			var skip: Button = player._intro_clip.get_node("%ContinueClip")
			await process_frame
			var center := skip.get_global_transform_with_canvas() * (skip.size / 2.0)
			_tap(player, player._point(center))
		else:
			_tap(player, Vector2(479, 813))
		_check(not is_instance_valid(player._intro_layer) and player._board.visible, "intro skip activates the board: " + id)
		await process_frame
	for label: Label in player.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			_check(label.get_visible_line_count() == label.get_line_count(), "clues fit the card: " + id + " " + label.text)
	player._reduce_motion = true
	if id == PLAYGROUND:
		_run_playground_story(player)
		player.queue_free()
		await process_frame
		return
	if id == STAIRS:
		if player._auto_inspection:
			await _run_auto_stairs_inspections(player)
		else:
			await _run_stairs_inspections(player)
		player._finish_button.pressed.emit()
		player._finish_button.pressed.emit()
		player.queue_free()
		await process_frame
		return
	if player._guided:
		await _run_guided(player, actions)
		player.queue_free()
		await process_frame
		return
	var first: Dictionary = actions[0]
	if first.get("mode", "drag") == "drag" and player._targets.size() > 1:
		var first_box := _subject_box(player, first.id)
		var wrong: String = Array(player._targets.keys()).filter(func(zone: String) -> bool: return zone != first.zone)[0]
		var wrong_pos: Vector2 = player._targets[wrong].get_rect().get_center()
		_drag(player, first_box.get_center(), wrong_pos)
		_check(player._run.completed.is_empty() and _subject_box(player, first.id).position == first_box.position, "wrong drop resets and keeps progress: " + id)
	for i in actions.size():
		var item: Dictionary = actions[i]
		var begin := _subject_box(player, item.id).get_center()
		if item.get("mode", "drag") == "tap":
			_tap(player, begin)
		else:
			var end: Vector2 = player._targets[item.zone].get_rect().get_center()
			if i == 1:
				_tap(player, begin)
				_tap(player, end)
			else:
				_drag(player, begin, end)
		await create_timer(0.18).timeout
		_check(player._run.completed.has(item.id), "touch placed " + item.id + " in " + id)
	_check(player._finish_button.visible, "conclusion appears after every action in " + id)
	player._finish_button.pressed.emit()
	player._finish_button.pressed.emit()
	player.queue_free()
	await process_frame

func _run_auto_stairs_inspections(player: Control) -> void:
	_check(player._inspection_id == "student" and player._inspection_card.visible, "stairs Skip leads directly to the first question")
	_check(player._action_buttons.is_empty() and not player._footer.visible and not player._brief.visible, "the question is the only entry action")
	_check(not player._inspection_card.has_node("Close") and not player._inspection_card.has_node("Next"), "linear questions have no extra buttons")
	_check(not player._inspection_card.has_node("QuestionProgress"), "linear questions have no number counter")
	var card_box: Rect2 = player._inspection_card.get_rect()
	var question_box: Rect2 = player._inspection_question.get_rect()
	var first_option_box: Rect2 = player._inspection_options.front().get_rect()
	var last_option_box: Rect2 = player._inspection_options.back().get_rect()
	var feedback_box: Rect2 = player._inspection_feedback.get_rect()
	var top_gap := first_option_box.position.y - question_box.end.y
	_check(card_box.size.x <= 500.0 and card_box.end.y <= 1024.0 and first_option_box.size.x <= 450.0, "the stairs card and its choices fit the compact portrait design")
	_check(top_gap >= 0.0 and top_gap <= 16.0 and last_option_box.end.y < feedback_box.position.y, "choices sit directly below the question, with feedback under the choices")
	_check(not player._header.has_node("RedFlower") and not player._inspection_card.has_node("RedFlower"), "stairs has no decorative flowers in the title or questions")
	for id: String in player._subjects:
		var subject: Control = player._subjects[id]
		_check(not subject.has_node("InspectionCheck") and subject.get_parent().has_meta(&"page_layout_selectable"), "scene areas stay editable without gameplay marks: " + id)
	player._reduce_motion = false
	player._restart()
	if is_instance_valid(player._intro_clip):
		if is_instance_valid(player._inspection_lives):
			_check(not player._inspection_lives.visible, "lives stay hidden during the opening film")
		var video: VideoStreamPlayer = player._intro_clip.get_node("%Video")
		var play: Button = player._intro_clip.get_node("%PlayClip")
		video.speed_scale = 4.0
		if play.visible:
			play.pressed.emit()
		var timeout := create_timer(8.0)
		while is_instance_valid(player._intro_layer) and timeout.time_left > 0.0:
			await process_frame
		await process_frame
		_check(player._inspection_id == "student" and player._inspection_card.visible, "natural movie ending also opens the first question automatically")
	player._reduce_motion = true
	var first_question: String = player._inspection_question.text
	var starting_lives: int = player._wrong_choices_left
	player._set_pause(true)
	player._answer_inspection(int(player._run.items["student"].inspection.steps[0].answer))
	player._answer_inspection((int(player._run.items["student"].inspection.steps[0].answer) + 1) % 3)
	_check(player._run.completed.is_empty() and player._inspection_question.text == first_question and player._wrong_choices_left == starting_lives, "pausing changes neither the question nor lives")
	player._set_pause(false)
	player.prepare_layout_editing()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame
	_check(not player._inspection_card.visible, "layout editor can see the movie scene without the question card")
	player.process_mode = Node.PROCESS_MODE_INHERIT
	await process_frame
	_check(player._inspection_question.text == first_question and player._inspection_id == "student", "leaving the layout editor restores the active question")

	for id: String in player._run.items:
		var steps: Array = player._run.items[id].inspection.steps
		var visual: Dictionary = player._skin.items[id]
		for step_index in steps.size():
			var step: Dictionary = steps[step_index]
			var answer := int(step.answer)
			_check(player._inspection_id == id and player._inspection_question.text == step.question, "correct answer leads to the next question without navigation: " + id)
			_check(player._inspection_question.get_visible_line_count() == player._inspection_question.get_line_count(), "whole question is readable")
			_check(player._inspection_feedback.get_visible_line_count() == player._inspection_feedback.get_line_count(), "correct feedback fits below the options")
			for option: Button in player._inspection_options:
				if option.visible:
					var option_box := option.get_rect()
					var text_fits := option.get_minimum_size().x <= first_option_box.size.x
					var inside_card := Rect2(Vector2.ZERO, card_box.size).encloses(option_box)
					_check(text_fits and inside_card, "the full option fits its row: " + option.text)
			if player._wrong_choice_limit == 0 or id == "student" or (id == "bag" and step_index == 1):
				var before: Texture2D = player._background.texture
				var lives: int = player._wrong_choices_left
				_press_inspection_option(player, (answer + 1) % step.options.size())
				_check(player._inspection_feedback.text == step.wrong and player._inspection_question.text == step.question and player._background.texture == before, "wrong option explains and offers an immediate retry")
				await process_frame
				_check(player._inspection_feedback.get_visible_line_count() == player._inspection_feedback.get_line_count(), "wrong feedback fits the card")
				_check(player._wrong_choices_left == maxi(0, lives - 1), "one incorrect answer costs one life")
			if step_index + 1 < steps.size():
				var lives: int = player._wrong_choices_left
				_touch_inspection_with_emulated_mouse(player, answer)
				_check(player._inspection_feedback.text == step.correct and player._wrong_choices_left == lives, "one touch advances only one question despite emulated mouse")
			else:
				_press_inspection_option(player, answer)
			await process_frame
			var confirmation: String = visual.get("step_backgrounds", {}).get(str(step_index + 1), "")
			if not confirmation.is_empty():
				_check(player._background.texture.resource_path == confirmation and not player._run.completed.has(id), "teacher confirmation opens its next question without marking release")
		_check(player._run.completed.has(id), "correct last answer records the completed action: " + id)
		if visual.has("result_background"):
			_check(player._background.texture.resource_path == visual.result_background, "plausible new scene after each completed action")
	_check(player._run.done() and not player._inspection_card.visible and player._finish_button.visible, "all automatic questions lead to completion")
	if player._skin.has("inspection_action_art"):
		var notice_box: Rect2 = player._notice.get_rect()
		var finish_box: Rect2 = player._finish_button.get_rect()
		_check(notice_box.end.y + 8.0 <= finish_box.position.y, "completion notice retains clearance above the finish button")

func _run_stairs_lives(pair: Array) -> void:
	var entry := {"id": STAIRS, "content_path": pair[0], "skin_path": pair[1], "reduced_motion": true, "muted": true}
	var player := Player.instantiate()
	var outcomes: Array[bool] = []
	player.configure(entry)
	player.finished.connect(func(won: bool, _elapsed: float) -> void: outcomes.append(won))
	root.add_child(player)
	await process_frame
	if not is_instance_valid(player._inspection_lives) or player._inspection_petals.size() != 3:
		_check(false, "stairs builds the three-petal lives display")
		player.queue_free()
		await process_frame
		return

	var title: Label = player._header.get_node("Title")
	var lives: Control = player._inspection_lives
	_check(lives.get_parent() == player._header and not lives is Panel, "title and unframed lives share one plaque")
	_check(Rect2(Vector2.ZERO, player._header.size).encloses(lives.get_rect()) and title.get_rect().end.y <= lives.position.y, "life indicator fits the title plaque below the title")
	var first: Dictionary = player._run.items["student"].inspection.steps[0]
	var first_wrong: int = (int(first.answer) + 1) % first.options.size()
	_check(player._wrong_choices_left == 3 and player._inspection_lives.visible, "stairs starts with three visible lives")
	_check(player._inspection_petals.all(func(petal: TextureRect) -> bool: return petal.self_modulate == Color.WHITE), "all three petals are bright before the first answer")
	_touch_inspection_with_emulated_mouse(player, first_wrong)
	_check(player._wrong_choices_left == 2 and player._inspection_lives.accessibility_name == "剩余生命 2", "one physical wrong touch costs one accessible life")
	_check(player._inspection_petals[2].self_modulate.a < 0.5 and player._inspection_petals[1].self_modulate == Color.WHITE, "wrong touch dims only the rightmost petal")
	_press_inspection_option(player, first_wrong)
	_check(outcomes.is_empty() and player._wrong_choices_left == 1 and player._inspection_question.text == first.question, "a distinct wrong attempt costs another life without advancing")
	_press_inspection_option(player, int(first.answer))
	await process_frame
	_check(player._inspection_id == "walker" and player._wrong_choices_left == 1, "a correct answer advances without restoring the lost lives")

	var second: Dictionary = player._run.items["walker"].inspection.steps[0]
	var second_wrong: int = (int(second.answer) + 1) % second.options.size()
	_touch_inspection_with_emulated_mouse(player, second_wrong)
	_check(outcomes == [false] and player._terminal and not player._inspection_card.visible, "zero lives emits exactly one terminal failure")
	var detail: Dictionary = player.result_detail()
	_check(detail.get("kind") == "wrong-choice-limit" and detail.get("reason") == second.wrong, "failure reviews the final wrong choice")
	_press_inspection_option(player, int(second.answer))
	_check(outcomes == [false] and not player._run.completed.has("walker"), "terminal run ignores late answers")
	player.prepare_result_backdrop()
	_check(not player._inspection_lives.visible, "terminal backdrop hides the life HUD")
	player.queue_free()
	await process_frame

	var retry := Player.instantiate()
	retry.configure(entry)
	root.add_child(retry)
	await process_frame
	_check(retry._wrong_choices_left == 3 and retry._inspection_id == "student", "replaying stairs starts the first question with all lives restored")
	retry.queue_free()
	await process_frame

func _run_stairs_inspections(player: Control) -> void:
	_check(player._targets.is_empty() and player._footer.visible, "stairs exposes choice tabs instead of drop zones")
	_check(player._subjects.keys() == ["student", "walker", "teacher", "bag"], "the four scene targets keep stable layers")
	var opening_background: Texture2D = player._background.texture
	_inspect_tab(player, 3)
	_check(not player._inspection_card.visible and player._notice.text == player._run.items["bag"].blocked, "stairs blocks releasing both queues early")
	_check(player._background.texture == opening_background and player._run.completed.is_empty(), "blocked release does not change the scene")
	_tap(player, _subject_box(player, "student").get_center())
	_answer_stairs_steps(player, "student")
	_inspect_tab(player, 2)
	_check(not player._inspection_card.visible and player._notice.text == player._run.items["teacher"].blocked, "stopping the first queue alone is not enough")
	_inspect_tab(player, 1)
	_answer_stairs_steps(player, "walker")
	_tap(player, _subject_box(player, "teacher").get_center())
	_answer_stairs_steps(player, "teacher")
	_inspect_tab(player, 3)
	_answer_stairs_steps(player, "bag")
	_check(player._run.completed.size() == 4 and player._run.done() and player._finish_button.visible, "waiting for teacher confirmation and choosing spaced release enable completion")

func _inspect_tab(player: Control, index: int) -> void:
	var tab: Button = player._action_buttons[index]
	_tap(player, player._footer.position + tab.get_rect().get_center())

func _answer_stairs_steps(player: Control, id: String) -> void:
	_check(player._inspection_id == id and player._inspection_card.visible, "stairs opens its inspection: " + id)
	var steps: Array = player._run.items[id].inspection.steps
	var visual: Dictionary = player._skin.items[id]
	for step_index in steps.size():
		var step: Dictionary = steps[step_index]
		var answer := int(step.answer)
		_check(player._inspection_question.text == step.question, "stairs asks the current decision: " + id)
		var before: Texture2D = player._background.texture
		_press_inspection_option(player, (answer + 1) % step.options.size())
		_check(player._inspection_feedback.text == step.wrong and not player._run.completed.has(id), "stairs explains wrong responses without progress: " + id)
		_check(player._background.texture == before, "wrong responses keep the current photograph")
		_press_inspection_option(player, answer)
		if step_index + 1 < steps.size():
			var next: Button = player._inspection_next
			_check(next.visible and player._inspection_feedback.text == step.correct and not player._run.completed.has(id), "waiting alone does not release the queues")
			_tap(player, player._inspection_card.position + next.get_rect().get_center())
			var confirmation: String = visual.get("step_backgrounds", {}).get(str(step_index + 1), "")
			if not confirmation.is_empty():
				_check(player._background.texture.resource_path == confirmation, "teacher confirmation has its own authored picture")
				var close: Button = player._inspection_card.get_node("Close")
				_tap(player, player._inspection_card.position + close.get_rect().get_center())
				_check(player._background.texture == before and not player._run.completed.has(id), "dismissing confirmation restores the report scene")
				_inspect_tab(player, player._run.items.keys().find(id))
				_check(player._background.texture.resource_path == confirmation, "reopening retains the pending confirmation step")
	_check(not player._inspection_card.visible and player._run.completed.has(id), "correct final decision records the response: " + id)
	if visual.has("result_background"):
		_check(player._background.texture.resource_path == visual.result_background, "the scene reacts to the completed action: " + id)

func _run_playground_story(player: Control) -> void:
	_check(player._subjects.is_empty() and player._targets.is_empty(), "story uses action buttons")
	_check(player._story_beat == "warmup", "class starts at the warmup decision")
	var dialogue: Panel = player._story_panel.get_node("Dialogue")
	_check(player._story_panel.get_theme_stylebox("panel") is StyleBoxEmpty, "the story layout has no enclosing background")
	var frame := dialogue.get_theme_stylebox("panel") as StyleBoxTexture
	var choice := player._story_actions[0].get_theme_stylebox("normal") as StyleBoxTexture
	_check(frame.texture.get_size() == Vector2(536, 254) and choice.texture.get_size() == Vector2(460, 61), "story art uses its native dimensions")
	_check(frame.modulate_color.a < 1.0 and choice.modulate_color.a < 1.0, "each control allows some scenery through")
	var first: Button = player._story_actions[0]
	var second: Button = player._story_actions[1]
	_check(first.position.y - dialogue.get_rect().end.y >= 15.0, "the scene is visible between the caption and actions")
	_check(second.position.y - first.get_rect().end.y >= 15.0, "the two action buttons are separated")
	_tap(player, player._story_panel.position + Vector2(268, 90))
	_check(player._story_beat == "warmup", "touching the space between controls does not choose an answer")
	for style: StyleBoxTexture in [frame, choice]:
		for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			_check(style.get_texture_margin(edge) == 25.0, "each corner keeps its native tile")
		_check(style.axis_stretch_horizontal == StyleBoxTexture.AXIS_STRETCH_MODE_TILE and style.axis_stretch_vertical == StyleBoxTexture.AXIS_STRETCH_MODE_TILE, "resize fills the story surface by tiling")

	_tap_story_action(player, 1)
	_check(player._story_beat == "wrong_warmup", "starting practice too early displays the teacher's reminder")
	_check(player._story_panel.size.y == 177.0, "a single action keeps the same bottom alignment")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "warmup", "emulated mouse does not submit a second choice on retry")
	_tap_story_action(player, 0)
	_check(player._story_beat == "crossing", "finishing warmup leads to the track")
	_tap_story_action(player, 1)
	_check(player._story_beat == "wrong_crossing", "crossing while others run shows a near miss")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "crossing", "retry stays at the active track")
	_tap_story_action(player, 0)
	_check(player._story_beat == "wait", "walking along the edge reaches the throwing group")
	_tap_story_action(player, 0)
	_check(player._story_beat == "wrong_wait", "a stationary ball does not give permission")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "wait", "retry returns to the throwing group")

	player._restart()
	_check(player._story_beat == "warmup", "restart returns to the first decision")
	_tap_story_action(player, 0)
	_tap_story_action(player, 0)
	_tap_story_action(player, 1)
	_check(player._story_beat == "permission", "waiting reveals the teacher's collection instruction")
	_check(player._story_actions[0].text == "进场捡球" and not player._story_actions[1].visible, "the player can collect only after permission")
	_tap_story_action(player, 0)
	_check(player._story_beat == "collected", "the balls return to the basket")
	_tap_story_action(player, 0)
	_check(player._story_beat == "collision", "assembly leads to the last decision")
	_tap_story_action(player, 1)
	_check(player._story_beat == "wrong_collision", "trying to continue leads to a call for help")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "collision", "retry returns to the student needing help")
	_tap_story_action(player, 0)
	_check(player._story_beat == "teacher_help", "reporting the collision brings the teacher")
	_tap_story_action(player, 0)
	_check(player._story_beat == "store_balls", "the player takes the equipment to its room")
	_tap_story_action(player, 1)
	_check(player._story_beat == "wrong_store_balls", "storing a heavy ball high up displays the rolling hazard")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "store_balls", "retry returns to the ball basket")
	_tap_story_action(player, 0)
	_check(player._story_beat == "store_ropes", "the low basket frees the player to store the rope")
	_tap_story_action(player, 0)
	_check(player._story_beat == "wrong_store_ropes", "the teacher explains why a rope should not go under the balls")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "store_ropes", "retry returns to the hooks")
	_tap_story_action(player, 1)
	_check(player._story_beat == "store_cones", "hanging the rope advances to the cones")
	_tap_story_action(player, 1)
	_check(player._story_beat == "wrong_store_cones", "leaving cones by the door displays the trip hazard")
	_tap_story_action(player, 0, true)
	_check(player._story_beat == "store_cones", "retry returns to the cone shelf")
	_tap_story_action(player, 0)
	_check(player._story_beat == "done" and player._story_actions[0].text == "完成练习", "the teacher dismisses the class after all items are stored")
	_tap_story_action(player, 0)
	_tap_story_action(player, 0)

func _tap_story_action(player: Control, index: int, with_emulated_mouse := false) -> void:
	var button: Button = player._story_actions[index]
	var point: Vector2 = player._story_panel.position + button.get_rect().get_center()
	if with_emulated_mouse:
		_emulated_mouse_button(player, point, true)
	_tap(player, point)
	if with_emulated_mouse:
		_emulated_mouse_button(player, point, false)

func _emulated_mouse_button(player: Control, point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.device = InputEvent.DEVICE_ID_EMULATION
	event.pressed = pressed
	event.position = player._design.get_global_transform_with_canvas() * point
	event.global_position = event.position
	root.push_input(event, true)

func _press_inspection_option(player: Control, index: int) -> void:
	var option: Button = player._inspection_options[index]
	_tap(player, player._inspection_card.position + option.get_rect().get_center())

func _touch_inspection_with_emulated_mouse(player: Control, index: int) -> void:
	var option: Button = player._inspection_options[index]
	var point: Vector2 = player._inspection_card.position + option.get_rect().get_center()
	_mouse_button(player, point, true, InputEvent.DEVICE_ID_EMULATION)
	_tap(player, point)
	_mouse_button(player, point, false, InputEvent.DEVICE_ID_EMULATION)

func _mouse_tap(player: Control, point: Vector2) -> void:
	for pressed in [true, false]:
		_mouse_button(player, point, pressed)

func _mouse_button(player: Control, point: Vector2, pressed: bool, device := 0) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.device = device
	event.position = player._design.get_global_transform_with_canvas() * point
	event.global_position = event.position
	root.push_input(event, true)

func _run_guided(player: Control, actions: Array) -> void:
	var initial: Texture2D = player._background.texture
	var previous: Texture2D = initial
	player.prepare_layout_editing()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	for item: Dictionary in actions:
		var anchor: Control = player._subjects[item.id].get_parent()
		_check(anchor.is_visible_in_tree() and anchor.has_meta(&"page_layout_selectable"), "guided drag anchor is visible in the editor: " + item.id)
	player.process_mode = Node.PROCESS_MODE_INHERIT
	var opening_dot := _marker_box(player, actions.front().id)
	var opening_marker: Control = player._subjects[actions.front().id].get_node("Marker")
	player._reduce_motion = false
	player._pulse_guided_dot(0.55)
	_check(opening_marker.modulate.a < 0.75, "current marker pulses during play")
	player._set_pause(true)
	await create_timer(0.15).timeout
	_check(opening_marker.modulate.a == 1.0, "pause makes the current marker static")
	player._set_pause(false)
	player._reduce_motion = true
	player._pulse_guided_dot(0.55)
	_check(opening_marker.modulate.a == 1.0, "reduced motion makes the marker static")
	_check(opening_marker.has_meta(&"page_layout_selectable"), "the marker has an editable path of its own")
	_check(opening_dot.size == Vector2(10, 10), "the released clinic marker is ten logical pixels")
	_check(not _subject_box(player, actions.front().id).has_point(opening_dot.get_center()), "the first prompt sits next to the student")
	var final_center := _marker_box(player, actions.back().id).get_center()
	_tap(player, final_center)
	_check(player._pending.is_empty() and player._run.completed.is_empty(), "future hotspots cannot start an action")
	for item: Dictionary in actions:
		var active: Array = player._subjects.keys().filter(func(id: String) -> bool: return player._subjects[id].visible)
		_check(active == [item.id] and player._notice.text == item.hint, "one actionable hotspot and prompt: " + item.id)
		var begin := _marker_box(player, item.id).get_center() + Vector2(-14, 0)
		_tap(player, begin)
		_check(player._pending == item.id and not player._subjects[item.id].visible, "the touch-sized area around the dot starts one timed tap: " + item.id)
		var visual: Dictionary = player._skin.items[item.id]
		var duration := float(visual.seconds)
		if item.has("simulate_minutes"):
			_check(player._background.texture != previous and player._simulation_feedback.visible, "a single click starts the pinch pose and simulation")
			await create_timer(0.65).timeout
			var fraction: float = player._simulation_bar.value
			_check(fraction > 0.0 and fraction < 1.0 and player._simulation_time.text.contains("15 分钟"), "simulation advances without keeping the button down")
			player._set_pause(true)
			await create_timer(0.3).timeout
			_check(player._pending == item.id and player._simulation_bar.value == fraction, "pause freezes simulated time")
			player._set_pause(false)
		await create_timer(duration + 0.18).timeout
		_check(player._run.completed.has(item.id), "the timed tap automatically completes: " + item.id)
		if visual.has("result_background"):
			_check(player._background.texture != previous, "patient artwork advances after " + item.id)
		previous = player._background.texture
		if item.has("simulate_minutes"):
			_check(not player._simulation_feedback.visible and not player._run.completed.has("check_bleeding"), "simulation returns to static check and requires a separate click")
	_check(player._finish_button.visible, "both injuries need to be treated before finishing")
	if player._rules.get("show_sources_in_settlement", false):
		_check(player.result_detail().sources == player._rules.sources, "opt-in sources reach the settlement")
	player._restart()
	_check(player._background.texture == initial and player._run.completed.is_empty() and not player._finish_button.visible, "restart restores the seated pose and first action")
	for item: Dictionary in actions:
		_tap(player, _subject_box(player, item.id).get_center())
		await create_timer(float(player._skin.items[item.id].seconds) + 0.12).timeout
	player._finish_button.pressed.emit()
	player._finish_button.pressed.emit()

func _marker_box(player: Control, id: String) -> Rect2:
	var box: Rect2 = player._subjects[id].get_node("Marker").get_rect()
	box.position += _subject_box(player, id).position
	return box

func _subject_box(player: Control, id: String) -> Rect2:
	var subject: Control = player._subjects[id]
	var start: Control = subject.get_parent()
	var box := subject.get_rect()
	box.position += start.position
	return box

func _tap(player: Control, point: Vector2) -> void:
	_touch(player, point, true)
	_touch(player, point, false)

func _drag(player: Control, origin: Vector2, target: Vector2) -> void:
	_touch(player, origin, true)
	var move := InputEventScreenDrag.new()
	move.position = player._design.get_global_transform_with_canvas() * target
	root.push_input(move, true)
	_touch(player, target, false)

func _touch(player: Control, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.pressed = pressed
	event.position = player._design.get_global_transform_with_canvas() * point
	root.push_input(event, true)

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
