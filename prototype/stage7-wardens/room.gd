extends Node2D

# G2 disposable room. Frame zero is the first input sample.
const NAMES = ["Knight", "Mage", "Ranger"]
const X = [160, 213, 264]
const COLORS = [Color("ffe198"), Color("cda1ff"), Color("ff9985")]
const MODES = ["Alternate", "Volley", "Stagger"]
const GAPS = [50, 3, 8]
const ROUND = 180
const FLOOR_Y = 140
var out: String
var mode := 0
var s: Dictionary
var replay := false
var batch := false
var hits_file: FileAccess
var frames: FileAccess
var jump := false
var attack := false

func fresh() -> Dictionary:
	return {"x":130.0,"y":126.0,"vx":0.0,"vy":0.0,"face":1,"hp":30,"boss":1000,
		"immune":0,"stun":0,"t":0,"age":-1,"seen":[],"lock":130.0,"contacts":0,
		"hits":0,"landed":0,"zones":[],"blade":Rect2(),"marks":[0,0,0],"loss":0}

func strike(a: Dictionary, ids: Array, base: int, execute: bool, tag: String) -> void:
	var before: int = a.boss
	var damage := base * (2 if execute and before <= 200 else 1)
	for i in ids:
		if i in a.seen:
			continue
		a.seen.append(i)
		a.marks[i] += 1
		var loss := mini(damage, a.boss)
		a.boss -= loss
		a.loss += loss
		a.landed += 1
		if hits_file and tag != "":
			hits_file.store_csv_line([tag,a.t,NAMES[i],before,damage,loss,a.boss,a.loss,str(a.marks)])

func directed() -> bool:
	var ok := true
	for c in [["sword",1000,100,[[0,1,2],[0,1,2]],700],["arrow",1000,100,[[0],[1],[2]],700],
			["dual",1000,100,[[0,1,2],[0,1,2]],400],["beam",1000,100,[[0,1,2],[0,1,2],[0,1,2]],100],
			["same",250,60,[[0,1]],130],["reverse",250,60,[[1,0]],130],["serial",250,60,[[0],[1]],70],
			["overflow",75,100,[[0,1,2]],0],["solo",1000,100,[[0]],900]]:
		var a := fresh()
		a.boss = c[1]
		for ids in c[3]:
			if c[0] in ["dual","beam"]:
				a.seen.clear()
			strike(a,ids,c[2],c[2] == 60,c[0])
			a.t += 1
		ok = ok and a.boss == c[4] and a.loss == c[1]-c[4] and (c[0] != "solo" or a.marks == [1,0,0])
	return ok

func zones(a: Dictionary, gap: int, t: int) -> Array:
	if t == 6+gap:
		a.lock = a.x
	var result := []
	for i in 3:
		var dt := t-36-i*gap
		if dt >= -30 and dt < [8,9,6][i]:
			var box: Rect2 = [Rect2(98,121,68,19),Rect2(a.lock-17,48,34,92),Rect2(8,122,256,5)][i]
			result.append([i,box,dt])
	return result

func step(a: Dictionary, gap: int, axis: int, leap: bool, swing: bool, tag := "") -> void:
	a.zones = zones(a,gap,a.t%ROUND)
	var ground: bool = a.y == 126
	if a.age == 16:
		a.age = -1
	elif a.age >= 0:
		a.age += 1
	if a.stun > 0:
		a.stun -= 1
	else:
		if swing and a.age < 0:
			a.age = 0
			a.seen.clear()
		if axis and a.age < 2:
			a.face = axis
		var cap := 32 if a.age >= 0 else 80
		a.vx = move_toward(clampf(a.vx,-cap,cap),axis*cap,((800.0 if ground else 600.0) if axis else (1200.0 if ground else 400.0))/60)
		if leap and ground:
			a.vy = -300.0
	if a.vy != -300.0 or not ground:
		a.vy = minf(400,a.vy+(15.0 if a.vy < 0 else 22.5))
	a.x = clampf(a.x+a.vx/60,15,305)
	a.y = minf(126,a.y+a.vy/60)
	if a.y == 126:
		a.vy = 0
	var body := Rect2(roundf(a.x)-7,roundf(a.y)-13,14,26)
	a.immune = maxi(0,a.immune-1)
	for z in a.zones:
		if z[2] >= 0 and body.intersects(z[1]):
			a.contacts += 1
			if a.immune == 0:
				a.hp -= 5
				a.hits += 1
				a.immune = 60
				a.stun = 6
				a.vx = -120 if a.x < X[z[0]] else 120
				a.age = -1
				if tag != "":
					hits_file.store_csv_line([tag,a.t,"player/"+NAMES[z[0]],a.hp+5,5,5,a.hp,"",""])
	a.blade = Rect2()
	if a.age >= 4 and a.age <= 8:
		a.blade = Rect2(roundf(a.x)+(6 if a.face > 0 else -42),roundf(a.y)-14,36,28)
		var ids := []
		for i in 3:
			if a.blade.intersects(target(i)):
				ids.append(i)
		strike(a,ids,10,false,tag)
	a.t += 1

func target(i: int) -> Rect2:
	return Rect2(X[i]-10,106,20,34)

func inputs(t: int, delay: int, stop: int, turn := false) -> Array:
	if turn and t >= 60:
		return [-1 if t < 94 else (1 if t == 98 else 0),t == 122+delay,t == 100 or t == 160]
	return [1 if t >= 10+delay and t < stop else (-1 if t == 64 else 0),
		t == 24+delay or t == 122+delay, t == 70 or t == 160]

func run_route(gap: int, delay: int, stop: int, tag := "") -> Dictionary:
	var a := fresh()
	for t in ROUND:
		var u := inputs(t,delay,stop)
		step(a,gap,u[0],u[1],u[2],tag)
		if tag != "":
			record(a,tag,u)
	return a

func scan() -> void:
	var file := FileAccess.open(out+"/scan.csv",FileAccess.WRITE)
	file.store_line("gap,safe,safe_with_hit,hits,contacts,screen")
	var best := [-1,-1,-1]
	for gap in 51:
		var safe := 0
		var wins := 0
		var hits := 0
		var contacts := 0
		for delay in range(0,11,2):
			for stop in range(36,61,4):
				var a := run_route(gap,delay,stop)
				hits += a.hits
				contacts += a.contacts
				if a.contacts == 0:
					safe += 1
					wins += int(a.landed > 0)
		var passed := safe >= 21 and wins >= 14
		file.store_csv_line([gap,safe,wins,hits,contacts,passed])
		if passed and (wins > best[0] or (wins == best[0] and safe >= best[1])):
			best = [wins,safe,gap]
	print("best [wins,safe,gap] ",best)

func record(a: Dictionary, tag: String, u: Array) -> void:
	frames.store_csv_line([tag,a.t-1,u[0],u[1],u[2],a.x,a.y,a.hp,a.boss,a.contacts,a.hits,a.age,a.lock,str(a.zones)])

func _ready() -> void:
	s = fresh()
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2:
		out = args[1]
		if args[0] == "scan":
			scan()
			get_tree().quit()

		elif args[0] == "measure":
			get_tree().quit(measure())
		elif args[0] == "capture":
			batch = true
			capture()

# Probe a real swing from this state, without walking or jumping during recovery.
func counter(a: Dictionary, gap: int) -> bool:
	if a.age >= 0 or a.stun or a.y != 126 or a.t%ROUND < 44:
		return false
	var b := a.duplicate(true)
	for f in 17:
		step(b,gap,0,false,f == 0)
		if b.contacts != a.contacts:
			return false
	return b.landed > a.landed

func measure() -> int:
	hits_file = FileAccess.open(out+"/hits.csv",FileAccess.WRITE)
	hits_file.store_line("case,t,target,snapshot,raw,actual,hp,leech_base,proc_counts")
	var ok := directed()
	frames = FileAccess.open(out+"/frames.csv",FileAccess.WRITE)
	frames.store_line("route,t,axis,jump,attack,x,y,hp,boss,contacts,hits,sword_age,lock,zones")
	var result := FileAccess.open(out+"/routes.csv",FileAccess.WRITE)
	result.store_line("mode,turn,delay,stop,hits,contacts,landed,safe_ground_x_at_179,counter_ticks")
	for m in 3:
		for turn in [false,true]:
			for delay in range(0,11,2):
				for stop in range(36,61,4):
					var a := fresh()
					var valid := []
					var x179 := -1
					var tag := "%s_%d_%d_%d" % [MODES[m],int(turn),delay,stop]
					for t in ROUND:
						if t <= ROUND-17 and counter(a,GAPS[m]):
							valid.append(t)
						var u := inputs(t,delay,stop,turn)
						step(a,GAPS[m],u[0],u[1],u[2],tag)
						record(a,tag,u)
						if t == 179 and a.y == 126:
							x179 = roundi(a.x)
					result.store_csv_line([MODES[m],turn,delay,stop,a.hits,a.contacts,a.landed,x179 if not a.contacts else -1,str(valid)])
	print("G1=",ok," routes=252 frames=45360")
	return 0 if ok else 1

func capture() -> void:
	for m in 3:
		mode = m
		s = fresh()
		for t in ROUND:
			var u := inputs(t,2,48,true)
			step(s,GAPS[m],u[0],u[1],u[2])
			queue_redraw()
			await RenderingServer.frame_post_draw
			if get_viewport().get_texture().get_image().save_png(out+"/%s_%03d.png" % [MODES[m],t]) != OK:
				get_tree().quit(2)
				return
	get_tree().quit()

func _input(e: InputEvent) -> void:
	if batch:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_1, KEY_2, KEY_3, KEY_R, KEY_P:
				if e.keycode in [KEY_1,KEY_2,KEY_3]:
					mode = e.keycode-KEY_1
				s = fresh()
				jump = false
				attack = false
				replay = e.keycode == KEY_P
			KEY_SPACE: jump = true
			KEY_J: attack = true
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
		attack = true

func _physics_process(_delta: float) -> void:
	if batch or s.hp <= 0 or s.boss <= 0 or (replay and s.t >= ROUND):
		return
	var axis := int(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT))-int(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
	var u := inputs(s.t,2,48,true) if replay else [axis,jump,attack]
	step(s,GAPS[mode],u[0],u[1],u[2])
	jump = false
	attack = false
	queue_redraw()

func label_at(x: float, y: float, msg: String, color := Color.WHITE, size := 17) -> void:
	draw_string(ThemeDB.fallback_font,Vector2(x,y),msg,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _draw() -> void:
	draw_rect(Rect2(0,0,960,540),Color("111a2a"))
	var t := maxi(0,s.t-1)%ROUND
	var gap: int = GAPS[mode]
	label_at(26,32,"L3   /   G2 PROTOTYPE      Can you dodge and finish a 17-frame slash?",Color("b9cce3"),20)
	label_at(26,66,"1 Alternate      2 Volley      3 Stagger",Color("bed4ea"))
	label_at(488,66,"%s   +%df      Round %02d    %03d / 180" % [MODES[mode],gap,1+floori(maxi(0,s.t-1)/180.0),t],Color("ffdb85"),19)
	draw_rect(Rect2(26,82,908,10),Color("38465b"))
	draw_rect(Rect2(26,82,908*s.boss/1000.0,10),Color("ff9678"))
	label_at(26,119,"Shared HP  %d / 1000       You  %d / 30       Hits  %d" % [s.boss,s.hp,s.hits])
	var cue := "Dodge  /  amber warns, red hits"
	if s.hp <= 0 or s.boss <= 0:
		cue = "Defeat   /   R retry" if s.hp <= 0 else "Clear   /   R retry"
	elif s.age >= 0:
		cue = "Slash  %02d / 17" % (s.age+1)
	elif counter(s,gap):
		cue = "COUNTER   /   strike now"
	label_at(615,119,cue,Color("74f0d0"),18)
	for i in 3:
		var rect := target(i)
		draw_rect(Rect2(rect.position*3,rect.size*3),COLORS[i])
		label_at(X[i]*3-27,309,NAMES[i],COLORS[i])
		label_at(X[i]*3-6,371,str(i+1),Color("152036"),22)
		var start := 36+gap*i
		draw_rect(Rect2(30+5*(start-30),142+i*10,150,6),Color("b98737"))
		draw_rect(Rect2(30+5*start,142+i*10,5*[8,9,6][i],6),Color("ff4768"))
	draw_line(Vector2(30+t*5,136),Vector2(30+t*5,175),Color.WHITE,2)
	for z in s.zones:
		var box := Rect2(z[1].position*3,z[1].size*3)
		var col := Color("ffbe48") if z[2] < 0 else Color("ff2044")
		draw_rect(box,Color(col,0.18 if z[2] < 0 else 0.7))
		draw_rect(box,col,false,3)
		label_at(32+300*z[0],201,NAMES[z[0]]+("   in %df" % -z[2] if z[2] < 0 else "   DANGER"),col)
	var pos := Vector2(roundf(s.x),roundf(s.y))*3
	draw_rect(Rect2(pos-Vector2(21,39),Vector2(42,78)),Color("ff7281") if s.stun else Color("6adbdc"))
	label_at(pos.x-8,pos.y+6,">" if s.face > 0 else "<",Color("182734"),21)
	if s.blade.has_area():
		draw_rect(Rect2(s.blade.position*3,s.blade.size*3),Color(0.4,1,0.8,0.65))
	draw_line(Vector2(24,420),Vector2(936,420),Color("83a2b8"),3)
	label_at(26,463,"A / D   Move          Space   Jump          Left click / J   Slash          R   Reset          P   Replay")
	label_at(26,506,"Replay  /  turn back after landing" if batch or replay else "Live  /  step through enemies, face them to strike",Color("7bdcca"))
