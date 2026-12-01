extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Catalog = preload("res://scripts/level_catalog.gd")
const ART := "res://assets/electric_ride/"
const FRAME := Vector2(576,1024)
const FIELD_Y := 100.0
const INK := Color("#213c39")
const PAPER := Color("#fff6df")
const GREEN := Color("#206d5a")
const ALERT := Color("#ab4235")
const HATS := ["cap","adult","hardhat","helmet","plain"]
const LABELS := ["装饰帽｜棉布","CCC · GB 811—2022｜58–62 cm","工业安全帽｜GB 2811","CCC · GB 811—2022｜50–54 cm","GB 811—2022｜50–54 cm｜未标 CCC"]
const REASONS := ["装饰帽没有头盔的防护结构。","这是成人尺码，52 厘米戴上会松。","工地安全帽不能代替乘员头盔。","","这顶没有 CCC 标志。"]
const SHELF := [Vector2(111,368),Vector2(288,368),Vector2(464,368),Vector2(172,513),Vector2(397,513)]
const LENS := Vector2(115,676)
const BASKET := Vector2(446,676)

var rules := Catalog.read_json("res://data/electric_ride.json")
var art := {}
var step := -1
var row: Dictionary
var elapsed := 0.0
var age := 0.0
var notice := ""
var bad := false
var paused := false
var pointer := -1
var dragging := ""
var pos := Vector2.ZERO
var origin := Vector2.ZERO
var angle_total := 0.0
var last_angle := 0.0
var valid_arc := true
var swing := 0
var held := 0.0
var flipped := -1
var inspected := {}
var strap_loose := false
var completed := false
var stock_clock := 60.0
var lens_at := -1

const Painted = preload("res://scripts/painted_chrome.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")
var sound := preload("res://scripts/electric_ride_audio.gd").new()
var next_tick := 0

var _pause_overlay: Control

func _ready() -> void:
	_pause_overlay = preload("res://scripts/pause_dialog.gd").install(self, _pause.bind(false), _restart)
	add_child(sound)
	Painted.hud(%Back,Painted.BACK,"返回地图")
	Painted.hud(%Pause,Painted.PAUSE,"暂停")
	%Back.pressed.connect(_leave)
	%Pause.pressed.connect(_pause.bind(true))
	$Hud/Dialogue/Skip.pressed.connect(_set_step.bind(0))
	for button: Button in [$Hud/Dialogue/Skip]:
		Painted.action(button,BUTTON_ART)
		for state in ["normal","hover","pressed","hover_pressed","disabled"]:
			var skin := button.get_theme_stylebox(state) as StyleBoxTexture
			skin.texture_margin_left = 20
			skin.texture_margin_right = 20
			skin.texture_margin_top = 15
			skin.texture_margin_bottom = 15
	resized.connect(_fit_hud)
	_fit_hud()
	for key in "street rain palace front mother_ride child_ride mother_rain child_rain child mother cousin bike helmet cap hardhat adult tape lens basket buckle coat umbrella shoe seat portrait".split(" "):
		art[key] = load(ART + key + ".webp")
	_set_step(-1)

func _fit_hud() -> void:
	$Hud.scale = Vector2.ONE*_zoom()
	$Hud.size = size/_zoom()

func _pause(value: bool) -> void:
	paused=value
	pointer=-1
	dragging=""
	held=0
	sound.freeze(value)
	_pause_overlay.visible=value
	queue_redraw()

func _leave() -> void:
	sound.stop_all()
	exited.emit()

func _dialogue() -> void:
	var intro := step<0
	$Hud/Dialogue/Skip.visible=intro
	$Hud/Dialogue/Speaker.text="妈妈" if intro or step>1 else "车行店员"
	$Hud/Dialogue/Progress.text="周末下午 · 江苏" if intro else "%02d / %02d   %s" % [step+1,rules.steps.size(),row.chapter]
	var caption := "小禾，去少年宫前，咱们先挑顶合适的头盔。" if intro else str(row.instruction)
	if not intro and not notice.is_empty():
		caption = notice + ("\n"+str(row.instruction) if not bad or step==8 else "")
	$Hud/Dialogue/Caption.text=caption
	$Hud/Dialogue/Caption.modulate=Color("#ab5544") if bad else Color.WHITE

func _set_step(value: int) -> void:
	step = value
	age = 0
	pointer = -1
	dragging = ""
	if step >= 0:
		row = rules.steps[step]
	$Backdrop.texture = art["street" if step<18 else ("rain" if step<22 else "palace")]
	sound.location(step>=18 and step<22)
	_dialogue()
	queue_redraw()

func _process(delta: float) -> void:
	if paused or completed: return
	age += delta
	if step < 0:
		if age >= 7.0: _set_step(0)
	else:
		elapsed += delta
		if step == 1:
			stock_clock -= delta
			if stock_clock <= 0:
				stock_clock = 60
				_fail("选购时间到了，再看一轮货架。已核对的标签保留。")
		if pointer >= 0: held += delta
	queue_redraw()

func _zoom() -> float:
	return minf(size.x / FRAME.x, size.y / FRAME.y)

func _offset() -> Vector2:
	return (size - FRAME * _zoom()) / 2

func _text(line: String, x: float, y: float, px := 23, color := INK, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(get_theme_default_font(),Vector2(x,y),line,align,width,px,color)

func _wrap(line: String, x: float, y: float, px: int, width: float, color: Color) -> void:
	var current := ""
	for ch in line:
		if get_theme_default_font().get_string_size(current+ch,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
			_text(current,x,y,px,color)
			y+=px+6
			current=""
		current+=ch
	_text(current,x,y,px,color)

func _panel(rect: Rect2, color: Color, radius := 18) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	draw_style_box(box, rect)

func _sprite(key: String, center: Vector2, bounds: Vector2, tint := Color.WHITE) -> void:
	var texture: Texture2D = art.get("helmet" if key == "plain" else key)
	if not texture: return
	var dims := texture.get_size()
	var extent := dims * minf(bounds.x/dims.x,bounds.y/dims.y)
	draw_texture_rect(texture,Rect2(center-extent/2,extent),false,tint)

func _world(p: Vector2) -> Vector2:
	return p + Vector2(0,FIELD_Y)

func _prop(key: String, p: Vector2, bounds: Vector2) -> void:
	_sprite(key,_world(p),bounds)

func _draw() -> void:
	if art.is_empty(): return
	draw_set_transform(_offset(),0,Vector2.ONE*_zoom())
	if step < 0:
		_prop("mother",Vector2(158,488),Vector2(230,445))
		_prop("child",Vector2(366,538),Vector2(196,350))
	elif step == 1:
		_draw_shop()
		_panel(Rect2(25,311,323,46),PAPER,14)
		_text("头围 52 cm     选购剩余 %d 秒" % maxi(0,ceili(stock_clock)),42,342,21,INK)
	else:
		_draw_field()

func _draw_shop() -> void:
	for i in HATS.size():
		var c: Vector2 = SHELF[i]
		_panel(Rect2(_world(c)-Vector2(73,62),Vector2(146,123)),Color("#fff6dfe9"),13)
		if flipped == i:
			_panel(Rect2(_world(c)-Vector2(58,33),Vector2(116,66)),INK,25)
			_panel(Rect2(_world(c)-Vector2(32,15),Vector2(64,30)),PAPER,4)
			_text("标签",_world(c).x-21,_world(c).y+8,20)
		elif dragging != str(i): _prop(HATS[i],c,Vector2(128,106))
	for y in [434,579]:
		_panel(Rect2(20,y+FIELD_Y,536,14),Color("#955f3d"),5)
	if dragging != "lens": _prop("lens",LENS,Vector2(87,89))
	_prop("basket",BASKET,Vector2(128,98))
	if dragging == "lens": _prop("lens",pos,Vector2(92,95))
	elif dragging.is_valid_int(): _prop(HATS[int(dragging)],pos,Vector2(124,105))
	if lens_at >= 0:
		_panel(Rect2(27,362,522,48),INK)
		_text(LABELS[lens_at],39,393,22,PAPER,498,HORIZONTAL_ALIGNMENT_CENTER)

func _draw_field() -> void:
	var idle := sin(elapsed*2.0)*2
	var reaction := sin(age*20)*maxf(0,1-age)*5 if bad else 0.0
	if not bad: idle -= sin(clampf(age*2,0,1)*PI)*5
	if step == 0 and dragging != "":
		_panel(Rect2(203,375,170,55),INK)
		_text("%d cm" % (52 if valid_arc else 49+int(elapsed*10)%6),203,411,26,PAPER,170,HORIZONTAL_ALIGNMENT_CENTER)
	if step < 10 or step >= 24:
		var face := Vector2(288+reaction,509+idle)
		if step == 9 and dragging != "": face.x += clampf(pos.x-origin.x,-20,20)
		_prop("portrait",face,Vector2(306,320))
		if step >= 4 and step not in [9,25]:
			_prop("front",face-Vector2(0,113),Vector2(188,134))
		if step in [5,6,7,8,9,24]:
			for sign_x in [-1,1]:
				var ear := _world(Vector2(288+60*sign_x,431))
				var jaw := _world(Vector2(288+48*sign_x,491))
				draw_polyline(PackedVector2Array([ear-Vector2(20,0),jaw,ear+Vector2(19,0)]),INK,5,true)
				if step >= 7: draw_line(jaw,_world(Vector2(288,529)),INK,5,true)
		if step == 25: _text("挂钩  J",65,652+FIELD_Y,25,INK)
	else:
		var wobble := sin(age*15)*6 if row.gesture in ["waitdrag","waithook"] and age<1.8 else 0.0
		_prop("bike",Vector2(280+wobble,560),Vector2(510,290))
		if step==21:
			for i in 3:
				var ripple := Vector2(195+i*66+fmod(elapsed*30,23),684+i%2*7)
				draw_arc(_world(ripple),12+fmod(elapsed*6+i*7,14),0,TAU,32,Color("#a4ddf2"),2,true)
		if step == 12: draw_arc(_world(Vector2(423,644)),54,0,TAU,48,Color(ALERT,0.5+0.4*sin(elapsed*7)),6,true)
		if step in [13,14]:
			_panel(Rect2(203,375,170,54),Color("#75766e") if step==13 else GREEN)
			_text("出发前 · 待戴盔" if step==13 else "双方已戴盔",203,411,20,PAPER,170,HORIZONTAL_ALIGNMENT_CENTER)
		if step in [13,14,15,24,25]:
			var mom := Vector2(169,467+idle)
			_prop("mother",mom,Vector2(171,270))
			if step > 13: _prop("adult",mom-Vector2(0,111),Vector2(89,62))
		if step == 14:
			_prop("cousin",Vector2(471,478),Vector2(135,240))
			_panel(Rect2(365,527,182,45),PAPER)
			_text("表哥 · 15 岁",378,559,22)
		if step in [11,12]: _prop("shoe",Vector2(354,630),Vector2(110,70))
		if step >= 16 and step <= 23:
			_prop("mother_rain" if step>=20 else "mother_ride",Vector2(250,467+idle),Vector2(193,269))
		if step >= 16 and step < 23:
			_prop("child_rain" if step>=21 else "child_ride",Vector2(402,508+idle),Vector2(124,201))
		if row.gesture in ["waitdrag","waithook"]:
			_panel(Rect2(132,365,312,53),GREEN if age>=1.8 else ALERT)
			_text("妈妈：扶稳了！" if age>=1.8 else "等一等，车还在晃……",132,400,22,PAPER,312,HORIZONTAL_ALIGNMENT_CENTER)
	var src := _src()
	var target := _dst()
	var center := pos if dragging != "" else src
	if row.gesture in ["turn","ring"]:
		var ring := PackedVector2Array()
		var done := PackedVector2Array()
		for i in 65:
			var a := TAU*i/64
			var v := Vector2(sin(a),-cos(a))*_radii()
			ring.append(_world(target)+v)
			if a<=absf(angle_total): done.append(_world(target)+v)
		draw_polyline(ring,PAPER,7,true)
		if done.size()>1: draw_polyline(done,GREEN,8,true)
	elif row.gesture not in ["hold","shake"]:
		draw_dashed_line(_world(src),_world(target),PAPER,4,10,true)
		draw_circle(_world(target),31,Color("#197755c8"))
		draw_arc(_world(target),32,0,TAU,42,PAPER,3,true)
		_text("↓",target.x-12,target.y+FIELD_Y+8,25,PAPER)
	if step == 9 and strap_loose and dragging != "": center.x += sin(elapsed*22)*11
	if row.gesture == "hold":
		draw_arc(_world(src),51,-PI/2,-PI/2+TAU*clampf(held,0.01,1.0),48,GREEN,9,true)
	if step==4:
		_panel(Rect2(203,632,170,44),PAPER)
		_text("后脑调节轮",227,662,21,GREEN)
	draw_circle(_world(center),39,Color("#ffeabaae"))
	match str(row.item):
		"dial":
			draw_circle(_world(target),34,INK)
			_text("↻",target.x-18,target.y+FIELD_Y+13,35,PAPER)
			draw_circle(_world(center),14,GREEN)
		"strap","lace","guard":
			var a := _world(center)
			draw_line(a-Vector2(26,13),a+Vector2(25,13),ALERT if step==12 else INK,11,true)
			draw_circle(a,10,PAPER)
		_:
			var bounds := Vector2(95,86)
			if row.item == "child": bounds=Vector2(126,178)
			if row.item == "helmet": bounds=Vector2(158,118)
			_prop("front" if row.item=="helmet" else row.item,center,bounds)
			if row.item=="child": _prop("front",center-Vector2(0,72),Vector2(68,49))

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready() and not completed:
		_pause(true)

func _radii() -> Vector2:
	return Vector2(104,26) if step == 0 else Vector2(65,65)

func _src() -> Vector2:
	return Vector2(row.x,row.y)

func _dst() -> Vector2:
	return Vector2(row.tx,row.ty)

func _input(event: InputEvent) -> void:
	var id := -2
	var pressed := false
	var motion := false
	var screen := Vector2.ZERO
	if event is InputEventScreenTouch:
		id = event.index
		pressed = event.pressed
		screen = event.position
	elif event is InputEventScreenDrag:
		id = event.index
		motion = true
		screen = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		id = -3
		pressed = event.pressed
		screen = event.position
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		id = -3
		motion = true
		screen = event.position
	else: return
	var p := (get_global_transform_with_canvas().affine_inverse()*screen-_offset())/_zoom()
	if completed: return
	if pressed and not motion:
		if pointer != -1: return
		if paused or step<0: return
		var hud_point := (screen-get_global_transform_with_canvas().origin)/_zoom()
		if hud_point.y < 108 or hud_point.y > $Hud.size.y-186: return
		_begin(id,p-Vector2(0,FIELD_Y))
	elif id == pointer and not paused:
		var at := p-Vector2(0,FIELD_Y)
		if motion: _move(at)
		else: _release(at)
	if pointer==id: get_viewport().set_input_as_handled()

func _hat_at(p: Vector2) -> int:
	for i in SHELF.size():
		if Rect2(SHELF[i]-Vector2(75,65),Vector2(150,130)).has_point(p): return i
	return -1

func _begin(id: int,p: Vector2) -> void:
	if step == 1:
		var hat := _hat_at(p)
		if p.distance_to(LENS)<64: dragging="lens"
		elif hat>=0: dragging=str(hat)
		else: return
	else:
		if step==13 and Rect2(203,200,170,54).has_point(p):
			_fail(row.error)
			return
		if p.distance_to(_src()) > 55: return
		dragging = row.item
	angle_total=0
	valid_arc=true
	swing=0
	held=0
	origin=p
	pos=p
	last_angle=((p-_dst())/_radii()).angle()
	pointer=id
	next_tick=1
	var cue := "pickup"
	match dragging:
		"tape": cue="pull"
		"strap","lace","coat","umbrella": cue="fabric"
		"seat": cue="seat"
		"guard": cue="tap"
		"shoe": cue="foot"
	sound.play(cue)

func _move(p: Vector2) -> void:
	pos=p
	if step==1: return
	if row.gesture in ["ring","turn"]:
		var radial := (p-_dst())/_radii()
		var angle := radial.angle()
		var delta := wrapf(angle-last_angle,-PI,PI)
		if row.gesture=="ring": angle_total+=delta
		else: angle_total=maxf(0,angle_total+delta)
		valid_arc=valid_arc and absf(radial.length()-1.0)<0.55
		last_angle=angle
		if row.gesture=="turn" and angle_total>=next_tick*PI/6:
			next_tick+=1
			sound.play("turn")
	elif row.gesture=="hold":
		valid_arc=valid_arc and p.distance_to(_src())<45
	elif row.gesture=="shake":
		var before := swing
		if swing==0 and absf(p.x-origin.x)>33: swing=1 if p.x>origin.x else -1
		elif absi(swing)==1 and (p.x-origin.x)*swing < -23: swing=2
		if before!=swing: sound.play("seat" if step==10 else "flip")

func _release(p: Vector2) -> void:
	_move(p)
	pointer=-1
	var item := dragging
	dragging=""
	if step==1:
		var hat := _hat_at(p)
		if item=="lens":
			if hat>=0 and hat==flipped:
				inspected[hat]=true
				sound.play("inspect")
				lens_at=hat
				notice="看清了，核对用途、认证和尺码。"
				bad=false
				_dialogue()
			else: _fail("先点帽子翻到内衬，再把放大镜移到标签。")
		elif p.distance_to(origin)<30:
			sound.play("flip")
			flipped=int(item)
			lens_at=-1
		elif p.distance_to(BASKET)<78:
			sound.play("basket")
			var index := int(item)
			if index!=3:
				stock_clock=maxf(0,stock_clock-5)
				_fail(REASONS[index]+"  扣 5 秒")
			elif not inspected.has(index): _fail(row.error)
			else: _advance()
		else: _fail("放回货架了。挑好的头盔放进篮子。")
		return
	if step==0: sound.play("rewind")
	var ok := false
	match str(row.gesture):
		"ring": ok=valid_arc and absf(angle_total)>TAU*0.86 and p.distance_to(_src())<34
		"turn": ok=valid_arc and angle_total>PI*0.90
		"shake": ok=swing==2
		"hold": ok=held>=1.0 and p.distance_to(_src())<45 and valid_arc
		_: ok=p.distance_to(_dst())<33 and p.distance_to(origin)>25
	if row.gesture in ["waitdrag","waithook"]: ok=ok and age>=1.8
	if step==8 and ok: strap_loose=p.distance_to(_dst())>21
	if step==9 and strap_loose: ok=false
	if ok: _advance()
	else:
		_fail(row.error)
		if step==9: _set_step(8)
	held=0

func _fail(message: String) -> void:
	notice=message
	bad=true
	age=0
	sound.play("wrong")
	_dialogue()

func _advance() -> void:
	notice=row.success
	bad=false
	if row.item=="buckle": sound.play("buckle")
	elif step==17: sound.play("start")
	sound.play("correct")
	if step+1==rules.steps.size():
		completed=true
		sound.stop_all()
		finished.emit(true,elapsed)
	else: _set_step(step+1)

func _restart() -> void:
	sound.stop_all()
	_pause(false)
	flipped=-1
	lens_at=-1
	inspected.clear()
	stock_clock=60
	strap_loose=false
	notice=""
	bad=false
	elapsed=0
	_set_step(-1)

func result_detail() -> Dictionary:
	return {"title":"平安到少年宫","summary":rules.summary,"sources":rules.sources,"safe_art":art.palace}
