extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Painted = preload("res://scripts/painted_chrome.gd")
const Sound = preload("res://scripts/night_ride_audio.gd")
const INK := Color("#33271c")
const GREEN := Color("#285e4d")
const BORDER := Color("#bc8958")
const DESIGN := Vector2(576, 1024)
const NIGHT := Color("#122733")
const PAPER := Color("#fff7e5")
const GOLD := Color("#ffcf79")
const MINT := Color("#96e2bd")
const CORAL := Color("#ffac9b")
const ART := "res://assets/night_ride/"
const Catalog = preload("res://scripts/level_catalog.gd")

var sound := Sound.new()
var rules := Catalog.read_json("res://data/night_ride.json")
var art := {}
var step := 0
var mode := "intro"
var elapsed := 0.0
var phase_time := 0.0
var feedback_time := 0.0
var feedback := ""
var mistake := false
var dragging := false
var held := 0.0
var origin := Vector2.ZERO
var cargo_demo := false
var finger := -2
var cursor := Vector2.ZERO
var reduced := false
var font: Font
var was_mode := "play"

func configure(entry: Dictionary) -> void:
	reduced = entry.get("reduced_motion", false)

var _pause_dialog: Control

func _ready() -> void:
	_pause_dialog = preload("res://scripts/pause_dialog.gd").install(self, _continue_ride, _begin)
	font = get_theme_default_font()
	for key in ["street","cabin","seated_girl","seated_boy","girl","boy","mom","seat","booster","cup","tablet","bag","toy","tongue","buckle","scooter"]:
		art[key] = load(ART + key + ".webp")
	add_child(sound)
	sound.bed("street")
	%Title.text = "天黑了，坐稳再走"
	Painted.hud(%Back, Painted.BACK, "返回地图")
	Painted.hud(%Pause, Painted.PAUSE, "暂停挑战")
	Painted.action($HUD/Dialogue/Skip, preload("res://assets/safety_choices/button.webp"))
	%Back.pressed.connect(func(): exited.emit())
	%Pause.pressed.connect(_pause_game)
	$HUD/Dialogue/Skip.pressed.connect(_begin)
	resized.connect(_fit_hud)
	_fit_hud()
	_sync_hud()
	_report()

func _fit_hud() -> void:
	var factor := _factor()
	$HUD.scale = Vector2.ONE*factor
	$HUD.size = size/factor

func _pause_game() -> void:
	if mode not in ["intro","play"]: return
	dragging=false
	was_mode=mode
	mode="pause"
	_pause_dialog.show()
	_report()

func _continue_ride() -> void:
	mode = was_mode
	_sync_hud()
	_report()

func _sync_hud() -> void:
	var a: Dictionary=rules.actions[mini(step,rules.actions.size()-1)]
	var visible_mode := was_mode if mode=="pause" else mode
	$Background.texture = art.street if visible_mode=="intro" or int(a.ch) in [1,10] else art.cabin
	$HUD/Header.visible = mode in ["intro","play"]
	$HUD/Dialogue.visible = mode in ["intro","play"]
	var intro := mode=="intro"
	$HUD/Dialogue/Skip.visible = intro
	$HUD/Dialogue/Line.offset_right = -169 if intro else -21
	$HUD/Dialogue/Speaker.text = "妈妈" if not (mistake and feedback_time>0) else "妈妈 · 再试一次"
	$HUD/Dialogue/Line.text = "天黑了，左边有车。小禾，带弟弟从路边上车。" if intro else (feedback if feedback_time>0 else a.instruction)

func _report() -> void:
	if OS.has_feature("web"):
		print("night_ride ", mode, " ", step)

func _process(dt: float) -> void:
	if mode in ["intro","play"]:
		phase_time += dt
		if mode == "intro" and phase_time >= 7.0:
			_begin()
		if mode == "play":
			elapsed += dt
			feedback_time = maxf(0, feedback_time - dt)
			if not cargo_demo and int(rules.actions[step].ch)==5 and phase_time>7.5 and not dragging:
				cargo_demo=true
				sound.play("brake")
				mistake=true
				feedback="妈妈试了试刹车，东西往前滑了！把它们收进网兜。"
				feedback_time=2
			if dragging:
				held += dt
	_sync_hud()
	queue_redraw()

func _begin() -> void:
	sound.restart()
	sound.bed("street")
	mode = "play"
	step = 0
	cargo_demo=false
	phase_time = 0
	elapsed = 0
	feedback_time = 0
	dragging = false
	_report()

func _factor() -> float:
	return minf(size.x / DESIGN.x, size.y / DESIGN.y)

func _point(pair: Array) -> Vector2:
	return Vector2(pair[0], 249 + float(pair[1]) * 0.81)

func _label(t: String, at: Vector2, px: int, color: Color = PAPER, width: float = -1, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font, at, t, align, width, px, color)

func _box(r: Rect2, c: Color, radius := 18) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = c
	if c==PAPER or c==Color("#edf5e3"):
		style.set_border_width_all(2)
		style.border_color=BORDER
	style.set_corner_radius_all(radius)
	draw_style_box(style, r)

func _sprite(key: String, center: Vector2, height: float, max_w := 500.0) -> void:
	var tex: Texture2D = art.get(key)
	if not tex:
		return
	var extent := tex.get_size() * minf(height/tex.get_height(), max_w/tex.get_width())
	draw_texture_rect(tex, Rect2(center-extent/2, extent), false)

func _body(key: String, p: Vector2, h: float) -> void:
	var offset := Vector2.ZERO
	if not reduced:
		offset.y = 2.0 * sin(elapsed*2.2)
		if feedback_time > 0:
			if mistake:
				offset.x += sin(feedback_time*29)*6
			else:
				offset.y -= absf(sin(feedback_time*8))*4
	_sprite(key, p+offset,h)

func _line(a: Vector2,b: Vector2) -> void:
	draw_line(a,b,Color("#283843"),15,true)
	draw_line(a,b,Color("#667d83"),4,true)

func _item(key: String,p: Vector2, big := false) -> void:
	if key in ["girl","boy"]:
		_body(key,p,148 if key=="girl" else 128)
	elif art.has(key):
		_sprite(key,p,112 if big else 78,120)
	elif key == "hand":
		draw_texture_rect(preload("res://assets/round_table/hand.webp"),Rect2(p-Vector2(36,38),Vector2(72,76)),false)
	elif key == "strap":
		_line(p+Vector2(-14,-20),p+Vector2(13,20))
		draw_arc(p,21,0,TAU,32,GOLD,3,true)
	else:
		_box(Rect2(p-Vector2(36,22),Vector2(72,44)),Color("#445f69"),12)
		var symbol := "回看" if key=="look" else ("把手" if key=="handle" else "锁窗")
		_label(symbol,p+Vector2(-36,7),18,PAPER,72,HORIZONTAL_ALIGNMENT_CENTER)

func _scene(ch: int) -> void:
	
	if ch == 0:
		_body("mom",Vector2(353,656),245)
		_body("girl",Vector2(435,714),180)
		_body("boy",Vector2(504,729),136)
	elif ch == 1:
		if step == 0:
			_body("boy",_point([504,493]),128)
		if mistake and feedback_time>0:
			draw_texture_rect(preload("res://assets/disaster_runner/rain-street-preparation-v1/car.png"),Rect2(14,749+(1-feedback_time)*85,105,110),false)
	elif ch == 2:
		if step>2: _sprite("seat",_point([150,562]),220)
		if step>3: _sprite("booster",_point([418,574]),100)
		if step>4: _body("seated_boy",_point([150,510]),180)
		_tag("副驾",Vector2(289,470),false)
	elif ch in [3,4]:
		var kid := "seated_boy" if ch==3 else "seated_girl"
		_sprite("seat" if ch==3 else "booster",Vector2(287,639 if ch==3 else 723),480 if ch==3 else 130,390)
		_body(kid,Vector2(287,646),450)
		if ch==3:
			if step>=7: _line(Vector2(236,555),Vector2(261,658))
			if step>=8: _line(Vector2(338,555),Vector2(311,658))
			_sprite("buckle",Vector2(287,680),54)
			if step>=9: _line(Vector2(261,658),Vector2(281,676))
			if step>=10: _line(Vector2(311,658),Vector2(293,676))
			if step>=8 and step<12:
				_box(Rect2(251,641,73,15),Color("#344b52"),5)
		else:
			if step>=14: _line(Vector2(236,550),Vector2(374,690))
			if step>=15: _line(Vector2(205,658),Vector2(374,690))
			_sprite("buckle",Vector2(374,690),57)
	elif ch in [5,6,7,8,9]:
		for pos in [150,410]:
			var p:=_point([pos,510])
			_sprite("seat" if pos==150 else "booster",p+Vector2(0,53),240 if pos==150 else 90)
			_body("seated_boy" if pos==150 else "seated_girl",p,184 if pos==150 else 219)
			if ch<9:
				_line(p+Vector2(-20,-35),p+Vector2(24,9))
				if pos==150: _line(p+Vector2(20,-35),p+Vector2(0,9))
				_line(p+Vector2(-22,9),p+Vector2(24,15))
		if ch==6 and step==21: _item("hand",_point([158,550]))
		if ch>=7: _tag("窗已锁",Vector2(480,499),false)
		if ch==5:
			for j in range(step+1,20):
				var cargo: Dictionary = rules.actions[j]
				_item(cargo.art,_point(cargo.start))
			_box(Rect2(204,805,174,58),Color("#334b51cc"))
			for j in range(6):
				draw_line(Vector2(216+22*j,809),Vector2(237+22*j,857),MINT,2)
		if ch==7:
			var bounce := absf(sin(feedback_time * 7))*75 if mistake and feedback_time>0 else 0.0
			_sprite("toy",Vector2(257,817-bounce),67)
			if bounce>0: _tag("急刹！",Vector2(290,459),false)
		if ch==8: _tag("P · 已停稳" if phase_time>=2.3 else "D · 减速中",Vector2(285,488),phase_time>=2.3)
		if ch==9 and step==26 and phase_time<2.5:
			_sprite("scooter",Vector2(480,460+phase_time*96),94)
	elif ch==10:
		_body("mom",Vector2(382,690),200)
		_body("boy",Vector2(421,747),116)
		if step==28: _body("girl",_point([470,687]),148)

func _tag(t: String,center: Vector2,active: bool) -> void:
	var w:=maxf(78,font.get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x+22)
	_box(Rect2(center-Vector2(w/2,17),Vector2(w,34)),Color("#edf5e3") if active else PAPER)
	_label(t,center+Vector2(-w/2,7),19,GREEN if active else INK,w,HORIZONTAL_ALIGNMENT_CENTER)

func _draw() -> void:
	if art.is_empty(): return
	var f:=_factor()
	draw_set_transform((size-DESIGN*f)/2,0,Vector2(f,f))
	var current: Dictionary = rules.actions[mini(step,rules.actions.size()-1)]
	var ch:=int(current.ch)
	_scene(0 if mode=="intro" else ch)
	if mode=="intro": return
	if mode=="finish" or mode=="sources":
		_box(Rect2(25,230,526,708),PAPER)
		_label("一起到家了",Vector2(53,301),34,GREEN)
		if mode=="finish":
			_label("坐后排，肩带过肩，腰带贴胯。",Vector2(52,435),25,INK)
			_label("手留车内，停稳看后方再开门。",Vector2(52,495),25,INK)
			_tag("查看知识来源",Vector2(288,742),false)
			_tag("领取小红花",Vector2(288,852),true)
		else:
			var j:=0
			for key: String in rules.sources:
				_tag(key+"  ↗",Vector2(288,365+j*58),false)
				j+=1
			_tag("返回",Vector2(288,855),true)
		return
	var start:=_point(current.start)
	var end:=_point(current.end)
	var moving:=cursor if dragging and current.kind not in ["hold","tap","park"] else start
	if mistake and feedback_time>0 and ch==5: moving.y+=absf(sin(feedback_time*PI))*75
	_tag("%02d / 10   %s" % [ch,rules.stages[ch-1]],Vector2(149,140-(size.y/_factor()-DESIGN.y)*0.5),false)
	if ch==1: _tag("左侧车道",Vector2(75,end.y),false)
	if start!=end:
		draw_circle(end,36,Color("#7fe1be44"))
		draw_arc(end,36,0,TAU,56,MINT,4,true)
		_tag(current.target,end+Vector2(0,-47 if end.y>800 else 48),true)
	draw_arc(moving,43,0,TAU,56,GOLD,3,true)
	if dragging and current.art=="strap" and current.kind!="hold": _line(start,moving)
	_item(current.art,moving,true)
	if dragging and current.kind=="hold":
		draw_arc(moving,48,-PI/2,-PI/2+TAU*minf(held,1),48,MINT,7,true)
	if not dragging: _tag(current.item,start+Vector2(0,-62),false)

func _gui_input(event: InputEvent) -> void:
	var raw: Vector2
	var pressed := false
	var motion := false
	var id := -1
	if event is InputEventScreenTouch:
		id=event.index
		raw=event.position
		pressed=event.pressed
	elif event is InputEventScreenDrag:
		id=event.index
		raw=event.position
		motion=true
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.device!=InputEvent.DEVICE_ID_EMULATION:
		raw=event.position
		pressed=event.pressed
	elif event is InputEventMouseMotion and event.device!=InputEvent.DEVICE_ID_EMULATION:
		raw=event.position
		motion=true
	else: return
	var p:=(raw-(size-DESIGN*_factor())/2)/_factor()
	if motion:
		if dragging and id==finger: cursor=p
		return
	if pressed:
		if dragging: return
		if mode=="intro": return
		if mode=="sources":
			if p.y>815: mode="finish"
			else:
				var i:=roundi((p.y-365)/58)
				if i>=0 and i<rules.sources.size() and absf(p.x-288)<150:
					OS.shell_open(rules.sources.values()[i])
			return
		if mode=="finish":
			if absf(p.x-288)<125:
				if absf(p.y-742)<40: mode="sources"
				elif absf(p.y-852)<45: finished.emit(true,elapsed)
			return
		var a: Dictionary=rules.actions[step]
		if p.distance_to(_point(a.start))<=55:
			dragging=true
			cursor=p
			origin=p
			finger=id
			held=0
		return
	if not dragging or finger!=id: return
	dragging=false
	var a:Dictionary=rules.actions[step]
	var route:=_point(a.end)-_point(a.start)
	var hit:=p.distance_to(_point(a.end))<=42
	if route.length()>0:
		hit=hit and (p-origin).dot(route.normalized())>=route.length()*0.55
	match str(a.kind):
		"hold": hit=hit and held>=0.85
		"park": hit=hit and phase_time>=2.3
		"traffic": hit=hit and phase_time>=2.5
		"pull": hit=hit and held<0.65
	if not hit:
		mistake=true
		feedback=a.error
		feedback_time=1.9
		sound.play("wrong")
		if a.kind=="traffic" or int(a.ch) in [5,7]: sound.play("brake")
		if a.kind=="traffic": phase_time=0
		_report()
		return
	step+=1
	phase_time=0
	mistake=false
	feedback_time=0.48
	feedback="咔哒，扣好了。" if str(a.item).contains("卡舌") else "好了，接着来。"
	sound.play("correct")
	sound.play(a.sound)
	if step==2 or step==27: sound.bed("street")
	if step==20: sound.bed("idle")
	if step==24: sound.bed("street")
	if step==21: sound.play("window")
	if step==rules.actions.size(): mode="finish"
	_report()

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT:
		dragging=false
		if is_node_ready() and mode in ["play","intro"]: _pause_game()
