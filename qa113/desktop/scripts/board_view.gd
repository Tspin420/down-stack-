extends Control
const EngineBoard = preload("res://scripts/board.gd")
const Handling = preload("res://scripts/handling.gd")
const HudInk = preload("res://scripts/menu_ink.gd")
const BLOCK_TEXTURE = preload("res://assets/block_tile.svg")
const COLORS =[Color.TRANSPARENT, Color("b295fa"), Color("6a96ff"), Color("ffae69"), Color("80d9a8"), Color("ff7e9f"), Color("69d9e2"), Color("f4d778"), Color("64758b")]
const GARBAGE_METER_ROWS = 20
const GARBAGE_GREEN_END = 8
const GARBAGE_YELLOW_END = 15
const GARBAGE_GREEN = Color("35f575")
const GARBAGE_YELLOW = Color("ffdf48")
const GARBAGE_RED = Color("ff293c")
const EMPTY_ROWS: Array =[]
static var _shape_cells = _make_shape_cells()
static var _preview_bounds = _make_preview_bounds()

# Retain the well, stats and previews between changes. The playfield and
# effects stay on this Control so their draw order and animation clock are unchanged.
var _surround: Node2D
# Only the time value changes continuously. Its geometry comes from _stats.
var _clock: Node2D
var _clock_at := Vector2.ZERO
var _clock_width := 0.0
# The meter and locked cells rarely change. Keep their draw commands below
# the moving piece and effects, including during the short pre-clear flash.
var _stack: Node2D

func _invalidate_stack():
 if _stack: _stack.queue_redraw()

func _new_pose(value: Dictionary) -> bool:
 return (value.get("piece") != data.get("piece") or value.get("rotation") != data.get("rotation")
  or value.get("x") != data.get("x") or value.get("y") != data.get("y")
  or value.get("ghost") != data.get("ghost") or value.get("alive") != data.get("alive")
  or value.get("completed") != data.get("completed") or value.get("flash") != data.get("flash"))

func _redraw_surround():
 if _surround: _surround.queue_redraw()
 if _clock: _clock.queue_redraw()
 _invalidate_stack()

func _surround_changed(value: Dictionary) -> bool:
 if value.get("goal",0) != data.get("goal",0): return true
 var sprint = value.get("goal",0) == 40
 if sprint and value.get("pieces") != data.get("pieces"): return true
 if not sprint and value.get("sent") != data.get("sent"): return true
 return (value.get("lines") != data.get("lines") or value.get("label") != data.get("label")
  or value.get("held") != data.get("held") or value.get("next") != data.get("next"))

var data: Dictionary = { }:
 set(value):
  if is_same(data, value): return
  if not own and data.has("grid") and value.get("pieces",0)>data.get("pieces",0) and data.get("piece",0)>0:
   # Remote snapshots do not include an impact event. Use the last landing projection.
   impact({"kind":data.piece,"rot":data.rotation,"at":Vector2i(data.x,data.ghost-EngineBoard.VISIBLE_TOP),"travel":0,"spin":0,"rows":value.get("flash",[]),"perfect":value.get("label","")=="PERFECT CLEAR"})
  var was_clearing = _clear_seconds > 0.0
  if not value.has("clear_frame"):
   _clear_seconds = 0.0
  elif value.pieces!=_clear_piece:
   _clear_piece = value.pieces
   _clear_seconds = 0.11
   set_process(true)
  var level = _pending_level(value)
  # Deserialization allocates fresh rows even when only the active piece moved.
  var grid_changed := not is_same(value.get("grid"), data.get("grid"))
  if grid_changed and not own:
   grid_changed = value.get("grid") != data.get("grid")
  var stack_changed = (grid_changed
   or value.get("clear_frame") != data.get("clear_frame") or was_clearing != (_clear_seconds > 0.0))
  if stack_changed or level != _garbage_level or value.get("goal") != data.get("goal"):
   _invalidate_stack()
  _garbage_level = level
  if _surround and _surround_changed(value):
   _surround.queue_redraw()
   _clock.queue_redraw()
  elif _clock and value.get("goal",0)==40 and value.get("elapsed") != data.get("elapsed"):
   _clock.queue_redraw()
  if stack_changed or _new_pose(value): queue_redraw()
  data = value
var player: Dictionary = { }:
 set(value):
  player = value
  _redraw_surround()
  queue_redraw()
var own = false:
 set(value):
  own = value
  _redraw_surround()
  queue_redraw()
var font = ThemeDB.fallback_font
var compact = false
var target_fraction = 0.92
var _pitch = 1.0
var _cap = 20.0
var _cell = 0.0
var _origin = Vector2.ZERO
var _preview_cell = 0.0
var _hold_rect = Rect2()
var _next_rect = Rect2()
var _preview_step = 0.0
# A delayed or final network snapshot must also settle if no newer board arrives.
var _clear_piece := -1
var _clear_seconds := 0.0
var _garbage_level = 0
var _garbage_track = Rect2()
static func _make_shape_cells() -> Array:
 var form = EngineBoard.new()
 var shapes =[]
 for kind in 8:
  var rotations =[]
  for rotation in 4: rotations.append(form.cells(kind, rotation))
  shapes.append(rotations)
 return shapes
static func _make_preview_bounds() -> Array[Rect2]:
 var bounds: Array[Rect2] =[Rect2()]
 for kind in range(1, 8):
  var low = Vector2(4, 4)
  var high = Vector2.ZERO
  for cell in _shape_cells[kind][0]:
   low = low.min(Vector2(cell))
   high = high.max(Vector2(cell) + Vector2.ONE)
  bounds.append(Rect2(low, high - low))
 return bounds
func _ready():
 HudInk.fonts()
 texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
 PieceTiles.prepare()
 _surround = Node2D.new()
 _surround.show_behind_parent = true
 _surround.draw.connect(_draw_surround)
 add_child(_surround)
 _clock = Node2D.new()
 _clock.show_behind_parent = true
 _clock.draw.connect(_draw_clock)
 add_child(_clock)
 _stack = Node2D.new()
 _stack.show_behind_parent = true
 _stack.draw.connect(_draw_stack)
 add_child(_stack)
 _update_layout()
 set_process(_clear_seconds>0.0 or not waves.is_empty())
func _notification(what: int):
 if what == NOTIFICATION_RESIZED:
  _update_layout()
 elif what == NOTIFICATION_THEME_CHANGED:
  _redraw_surround()
func _update_layout():
 # Round in output pixels even when the viewport uses canvas stretch.
 _pitch = maxf(0.1,get_viewport().get_stretch_transform().get_scale().x)
 var limit = minf(size.y/21.25,get_viewport_rect().size.y*target_fraction/20.0)
 var sprint = data.get("goal",0)==40
 var full_width = 16.9 if sprint else 17.5
 _cell = maxf(1,floorf(minf(limit,size.x/(14.1 if compact else full_width))*_pitch))/_pitch
 _preview_cell = maxf(1,floorf(_cell*0.62*_pitch))/_pitch
 var side = _cell*2.98
 _cap = 0.82*_cell
 _preview_step = _cell*1.62
 _origin = (Vector2((size.x-10*_cell)/2,(size.y-19*_cell)/2)*_pitch).round()/_pitch
 _hold_rect = Rect2(_origin+Vector2(-side-_cell*(0.36 if sprint else 0.67),0),Vector2(side,_cap+_preview_step))
 _next_rect = Rect2(_origin+Vector2(_cell*10.36,0),Vector2(side,_cap+_preview_step*5))
 if compact:
  _origin.x = roundf((size.x-12.73*_cell)*0.5*_pitch)/_pitch
  _hold_rect.position = _origin+Vector2(10.27*_cell,0)
  _next_rect.position = _hold_rect.position+Vector2(0,2.62*_cell)
 var rail_width = maxf(4,roundf(_cell*_pitch*0.27))/_pitch
 var gap = maxf(3,roundf(_cell*_pitch*0.17))/_pitch
 _garbage_track = Rect2(_origin-Vector2(gap+rail_width,0),Vector2(rail_width,_cell*20))
 _redraw_surround()
 queue_redraw()

static func _pending_level(snapshot: Dictionary) -> int:
 var total = 0
 for packet in snapshot.get("pending", EMPTY_ROWS):
  total += int(packet.amount)
  if total >= GARBAGE_METER_ROWS: return GARBAGE_METER_ROWS
 return total

static func _garbage_color(row: int) -> Color:
 if row <= GARBAGE_GREEN_END: return GARBAGE_GREEN
 if row <= GARBAGE_YELLOW_END: return GARBAGE_YELLOW
 return GARBAGE_RED

func _process(dt: float):
 var was_clearing = _clear_seconds > 0.0
 _clear_seconds = maxf(0.0,_clear_seconds-dt)
 if _clear_seconds <= 0.0:
  if was_clearing: _invalidate_stack()
  queue_redraw()
 for i in range(waves.size()-1,-1,-1):
  waves[i].age += dt
  if waves[i].age >= waves[i].life: waves.remove_at(i)
 set_process(_clear_seconds>0.0 or not waves.is_empty())
var neon = true:
 set(value):
  neon = value
  _redraw_surround()
  queue_redraw()
var neon_ghost = true:
 set(value):
  neon_ghost = value
  queue_redraw()
var waves = []
# Three rows of 256-pixel artwork: solid, ghost and ripple, with an eight-pixel gutter.
const PieceTiles = preload("res://scripts/piece_tiles.gd")
const TUBES = [Color.TRANSPARENT,Color("b33cff"),Color("296cff"),Color("ff871c"),Color("00f778"),Color("ff245d"),Color("00eaff"),Color("ffdb19"),Color("8297af")]

func block(at: Vector2, cell: float, kind: int, ghost: bool = false, canvas: CanvasItem = self):
 if neon_ghost if ghost else neon:
  canvas.draw_texture_rect(PieceTiles.tile(kind,ghost),Rect2(at,Vector2.ONE*cell).grow(cell/8),false)
 else:
  classic(at,cell,kind,ghost,canvas)

func impact(event):
 if not neon and event.travel <= 0 and event.rows.size() != 4 and not event.perfect: return
 var w = event.duplicate()
 w.age = 0.0
 w.life = 0.62 if w.perfect or w.rows.size()==4 else 0.45
 w.center = Vector2.ZERO
 for offset in _shape_cells[w.kind][w.rot]:
  w.center += Vector2(w.at+offset)/4.0
 waves.append(w)
 if waves.size()>12: waves.pop_front()
 set_process(true)
 queue_redraw()

static func pulse_strength(delta,t,kind):
 if kind==0 or delta>1.6 or delta< -3.2: return 0.0
 return smoothstep(-3.2,0.0,delta)*(1.0-smoothstep(0.0,1.6,delta))*(1.0-smoothstep(0.48,1.0,t))

func _effects():
 for w in waves:
  var t = w.age/w.life
  var c = TUBES[w.kind]
  var quad = w.rows.size()==4
  for offset in _shape_cells[w.kind][w.rot]:
   var p = Vector2(w.at+offset)
   if p.y<0: continue
   if w.travel>0 and w.age<0.16:
    var length = minf(p.y,w.travel)*(1-w.age/0.16)
    var bottom = _origin+(p+Vector2(0.5,0.5))*_cell
    var top = bottom-Vector2.DOWN*length*_cell
    var dx = Vector2.RIGHT*_cell*0.45
    var bright = Color(c,0.49*(1-w.age/0.16))
    var dim = Color(c,0)
    draw_polygon(PackedVector2Array([top-dx,top+dx,bottom+dx,bottom-dx]),PackedColorArray([dim,dim,bright,bright]))
  if neon: _draw_block_ripple(w,t)
  if quad or w.perfect:
   var highlight = Color("ffe781") if w.perfect else Color("34eaff")
   for side in [0,10]:
    var a = _origin+Vector2(side,20*(1-t))*_cell
    draw_line(a,a+Vector2.DOWN*minf(20*t,6)*_cell,Color(highlight,1-t),4)

func _draw_block_ripple(w,t: float):
 var center: Vector2 = w.center
 # Sample the wave at occupied cell centers on the post-clear grid.
 var radius = w.age*28.0
 for y in 20:
  if absf(y-center.y)>radius+1.6: continue
  var row = data.grid[y+EngineBoard.VISIBLE_TOP]
  for x in 10:
   var k = int(row[x])
   if k==0: continue
   var distance = Vector2(x,y).distance_to(center)
   var delta = distance-radius
   var strength = pulse_strength(delta,t,k)
   if strength<=0.0: continue
   var rect = Rect2(_origin+Vector2(x,y)*_cell,Vector2.ONE*_cell)
   draw_texture_rect(PieceTiles.tile(k,false,true),rect.grow(_cell/8),false,Color(Color.WHITE,strength))
   if w.spin: draw_rect(rect.grow(-2),Color("ff69df",strength*0.8),false,2)

func classic(at: Vector2, cell: float, kind: int, ghost: bool = false, canvas: CanvasItem = self):
 var rect = Rect2(at + Vector2(1, 1), Vector2(cell - 2, cell - 2))
 if ghost:
  canvas.draw_rect(rect, Color(COLORS[kind], 0.055))
  canvas.draw_rect(rect, Color(COLORS[kind], 0.6), false, 1.0)
 else:
  canvas.draw_texture_rect(BLOCK_TEXTURE, rect, false, COLORS[kind])
func miniature(kind: int, slot: Rect2, cell: float):
 if kind <= 0 or kind >= _preview_bounds.size(): return
 var bounds: Rect2 = _preview_bounds[kind]
 var at = slot.get_center() - bounds.size * cell / 2 - bounds.position * cell
 for c in _shape_cells[kind][0]: block(at + Vector2(c) * cell, cell, kind, false, _surround)
const HUD_GLASS=Color("38ded6")
const HUD_QUIET=Color("a3bdca")
var hud_paths:Dictionary={}

func _hud_path(rect:Rect2)->PackedVector2Array:
 if hud_paths.has(rect):return hud_paths[rect]
 if hud_paths.size()>48:hud_paths.clear()
 var a:=rect.position
 var b:=rect.end
 var c:=clampf(_cell*0.105,2.0,7.0)
 var path:=PackedVector2Array([a+Vector2(c,0),Vector2(b.x-c,a.y),Vector2(b.x,a.y+c),
  b-Vector2(0,c),b-Vector2(c,0),Vector2(a.x+c,b.y),Vector2(a.x,b.y-c),a+Vector2(0,c),a+Vector2(c,0)])
 hud_paths[rect]=path
 return path

func _panel_light(panel:Rect2,hue:Color,power:float)->void:
 if minf(panel.size.x,panel.size.y)<5.0:return
 var path:=_hud_path(panel)
 var spacing:=clampf(_cell*0.042,0.95,2.4)
 _surround.draw_colored_polygon(path.slice(0,path.size()-1),Color("081b20").lerp(Color(hue.darkened(0.91)),0.27))
 for pair in [[7.2,0.038],[4.4,0.080],[2.5,0.19],[1.52,0.34]]:
  _surround.draw_polyline(path,Color(hue,power*pair[1]),maxf(0.8,spacing*pair[0]),true)
 _surround.draw_polyline(path,Color(hue.lerp(Color.WHITE,0.42),power*0.98),maxf(0.94,spacing*0.88),true)
 _surround.draw_polyline(_hud_path(panel.grow(-spacing*1.93)),Color(hue,power*0.24),maxf(0.68,spacing*0.55),true)
 var r:=panel.position
 var cut:=clampf(_cell*0.105,2.0,7.0)
 var l:=minf(panel.size.x*0.22,_cell*0.58)
 var cap:=PackedVector2Array([r+Vector2(0,l*0.64),r+Vector2(0,cut),r+Vector2(cut,0),r+Vector2(l,0)])
 HudInk.trace(_surround,cap,hue,spacing*0.90,power*0.92)
 var end:=panel.end
 _surround.draw_polyline(PackedVector2Array([end-Vector2(l*0.65,0),end-Vector2(cut,0),end-Vector2(0,cut),end-Vector2(0,l*0.53)]),
  Color(hue.lightened(0.36),power*0.70),maxf(0.8,spacing*0.72),true)

func _draw_previews():
 for panel in [_hold_rect,_next_rect]:
  _panel_light(panel,HUD_GLASS,0.91)
  var title:="HOLD" if panel==_hold_rect else "NEXT"
  var point_size:=maxi(8,roundi(_cell*0.34))
  _surround.draw_string(HudInk.interface_face,panel.position+Vector2(0,_cap*0.75),title,HORIZONTAL_ALIGNMENT_CENTER,panel.size.x,point_size,Color("c8edea"))
  var pad:float=_cell*0.25
  var line_y:float=panel.position.y+_cap*0.96
  _surround.draw_line(Vector2(panel.position.x+pad,line_y),Vector2(panel.end.x-pad,line_y),Color(HUD_GLASS,0.23),maxf(0.7,_cell*0.015),true)
 var slot_size = Vector2(_hold_rect.size.x,_preview_step)
 miniature(int(data.get("held",0)),Rect2(_hold_rect.position+Vector2(0,_cap),slot_size),_preview_cell)
 var next = data.get("next",EMPTY_ROWS)
 for i in mini(5,next.size()):
  miniature(int(next[i]),Rect2(_next_rect.position+Vector2(0,_cap+i*_preview_step),slot_size),_preview_cell)

func _hud_fit(typeface:Font,value:String,width:float,requested:float)->int:
 var pts:=maxi(7,roundi(requested))
 var w:=typeface.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,pts).x
 return maxi(7,mini(pts,floori(pts*width/maxf(w,1))))

func _stats():
 var sprint:bool=data.get("goal",0)==40
 var panel_x:float=_hold_rect.position.x
 var start_y:float=(_next_rect.end.y if compact else _hold_rect.end.y)+_cell*0.34
 var bottom_y:float=(start_y+_cell*(6.25 if sprint else 5.0)) if compact else _next_rect.end.y
 var stats_rect:=Rect2(panel_x,start_y,_hold_rect.size.x,bottom_y-start_y)
 var width:float=stats_rect.size.x
 var inset:=maxf(4.0,_cell*0.25)
 var ink:=Color("ff69ce") if own else Color("71e0f3")
 _panel_light(stats_rect,HUD_GLASS,0.67)
 var header_height:float=_cell*1.06
 var square:float=_cell*0.14
 var square_pos:=stats_rect.position+Vector2(inset,_cell*0.50)
 _surround.draw_rect(Rect2(square_pos,Vector2.ONE*square),Color(ink,0.25))
 _surround.draw_rect(Rect2(square_pos,Vector2.ONE*square),ink,false,maxf(0.8,_cell*0.024),true)
 var name_text:=str(player.get("name",""))
 var name_at:=Vector2(panel_x+inset+square+_cell*0.16,start_y+_cell*0.69)
 var nwidth:float=width-inset*2-square-_cell*0.16
 var name_pts:=_hud_fit(HudInk.interface_face,name_text,nwidth,_cell*0.38)
 _surround.draw_string(HudInk.interface_face,name_at,name_text,HORIZONTAL_ALIGNMENT_LEFT,nwidth,name_pts,Color("e7eeee"))
 var rows=[["LINES",str(data.get("lines",0))+(" / 40" if sprint else "")],["PIECES" if sprint else "SENT",str(data.get("pieces" if sprint else "sent",0))]]
 if sprint:rows.append(["TIME",""])
 var row_height:float=(stats_rect.size.y-header_height)/rows.size()
 for i in rows.size():
  var y:float=start_y+header_height+i*row_height
  _surround.draw_line(Vector2(panel_x+inset,y),Vector2(panel_x+width-inset,y),Color(HUD_GLASS,0.20),maxf(0.55,_cell*0.014),true)
  var caption:String=rows[i][0]
  var value:String=rows[i][1]
  var label_size:=maxi(7,roundi(_cell*0.285))
  _surround.draw_string(HudInk.interface_face,Vector2(panel_x+inset,y+row_height*0.38),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,label_size,HUD_QUIET)
  var at := Vector2(panel_x+inset,y+row_height*0.81)
  if caption=="TIME":
   _clock_at = at
   _clock_width = width-2*inset
   continue
  var pts:=_hud_fit(HudInk.interface_face,value,width-2*inset,_cell*0.58)
  _surround.draw_string(HudInk.interface_face,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,pts,Color("f2f7f8"))
 if data.get("label","")!="":
  var message:String=data.label
  var pts:=_hud_fit(HudInk.interface_face,message,width,_cell*0.39)
  _surround.draw_string(HudInk.interface_face,Vector2(panel_x,stats_rect.end.y+_cell*0.71),message,HORIZONTAL_ALIGNMENT_CENTER,width,pts,Color("ffdc7c"))

func _draw_clock():
 if player.is_empty() or data.get("goal",0)!=40: return
 var value := Handling.time_text(data.get("elapsed",0.0))
 var pts := _hud_fit(HudInk.mono,value,_clock_width,_cell*0.47)
 _clock.draw_string(HudInk.mono,_clock_at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,pts,Color("9affe3"))

func _draw_garbage():
 if data.get("goal", 0) == 40: return
 # Lay out the entire rail in framebuffer pixels, including the parent offset.
 var to_pixels = get_viewport().get_stretch_transform()*get_global_transform_with_canvas()
 var start = Vector2i((to_pixels*_garbage_track.position).round())
 var finish = Vector2i((to_pixels*_garbage_track.end).round())
 var track = Rect2i(start,finish-start)
 if not track.has_area(): return
 _stack.draw_set_transform_matrix(to_pixels.affine_inverse())
 _stack.draw_rect(track.grow(1),Color("834c77"))
 _stack.draw_rect(track,Color("251b2b"))
 var divider = maxi(1,roundi(track.size.x*0.2))
 var core_width = maxi(1,roundi(track.size.x*0.36))
 var core_x = start.x+floori((track.size.x-core_width)*0.5)
 # Each lamp needs one lit pixel and a gap to its neighbor.
 var slots = mini(GARBAGE_METER_ROWS,(track.size.y+divider)/(divider+1))
 if slots<1:
  _stack.draw_set_transform_matrix(Transform2D.IDENTITY)
  return
 var lamp_height = floori(float(track.size.y-(slots-1)*divider)/slots)
 var used = slots*lamp_height+(slots-1)*divider
 var base = track.end.y-floori(float(track.size.y-used)/2.0)
 for i in ceili(float(_garbage_level)*slots/GARBAGE_METER_ROWS):
  var row = ceili(float(i+1)*GARBAGE_METER_ROWS/slots)
  var color = _garbage_color(mini(row,_garbage_level))
  var bottom = base-i*(lamp_height+divider)
  var light = Rect2i(start.x,bottom-lamp_height,track.size.x,lamp_height)
  _stack.draw_rect(light.grow_individual(divider,0,divider,0),Color(color,0.25))
  _stack.draw_rect(light,color)
  _stack.draw_rect(Rect2i(core_x,light.position.y,core_width,light.size.y),color.lightened(0.26))
 _stack.draw_set_transform_matrix(Transform2D.IDENTITY)

func _draw_well(origin: Vector2, width: float, height: float, cell: float):
 var well = Rect2(origin, Vector2(width, height))
 _surround.draw_rect(well,Color("03080f"))
 for y in range(1,20): _surround.draw_line(origin+Vector2(0,y*cell),origin+Vector2(width,y*cell),Color("243344"),maxf(1.25,cell*0.044),true)
 for x in range(1,10): _surround.draw_line(origin+Vector2(x*cell,0),origin+Vector2(x*cell,height),Color("243344"),maxf(1.25,cell*0.044),true)
 var rim = well.grow(2)
 var tube_scale = clampf(cell/38.0,0.55,1.65)
 for weight in [12,7,4,2,1]:
  var tint = Color("ff21c3",0.85/weight) if weight>2 else (Color("ff48d6") if weight==2 else Color("ffcef2"))
  _surround.draw_rect(rim,tint,false,maxf(1,weight*tube_scale),true)
 for side in [0,1]:
  for pct in [0.23,0.77]:
   _surround.draw_rect(Rect2(rim.position+Vector2(rim.size.x*pct,rim.size.y*side)-Vector2(1,3),Vector2(2,6)),Color("7d536d"))

func _draw_surround():
 if player.is_empty(): return
 _stats()
 _draw_well(_origin, _cell*10, _cell*20, _cell)
 _draw_previews()

func _draw_stack():
 if player.is_empty(): return
 _draw_garbage()
 if not data.has("grid"): return
 var cell = _cell
 var origin = _origin
 var clearing: PackedByteArray = data.get("clear_frame",PackedByteArray()) if _clear_seconds>0.0 else PackedByteArray()
 for y in range(EngineBoard.VISIBLE_TOP, EngineBoard.H):
  for x in 10:
   var v = int(data.grid[y][x]) if clearing.is_empty() else int(clearing[(y-EngineBoard.VISIBLE_TOP)*10+x])
   if v: block(origin + Vector2(x, y - EngineBoard.VISIBLE_TOP) * cell, cell, v, false, _stack)

func _draw():
 if player.is_empty(): return
 var cell = _cell
 var origin = _origin
 var width = cell * 10
 var height = cell * 20
 if not data.has("grid"):
  draw_string(font, origin + Vector2(0, height / 2), "Waiting for board…", HORIZONTAL_ALIGNMENT_CENTER, width, 14, Color("aab7ca"))
  return
 var clearing: PackedByteArray = data.get("clear_frame",PackedByteArray()) if _clear_seconds>0.0 else PackedByteArray()
 var kind = int(data.get("piece", 0))
 if kind:
  for c in _shape_cells[kind][int(data.get("rotation", 0))]:
   var x = int(data.x) + c.x
   var ghost = int(data.get("ghost", data.y)) + c.y - EngineBoard.VISIBLE_TOP
   var y = int(data.y) + c.y - EngineBoard.VISIBLE_TOP
   if ghost >= 0 and ghost < 20: block(origin + Vector2(x, ghost) * cell, cell, kind, true)
   if y >= -1 and y < 20: block(origin + Vector2(x, y) * cell, cell, kind)
 if clearing.is_empty():
  _effects()
 else:
  for row in data.flash:
   if row>=EngineBoard.VISIBLE_TOP:
    var band = Rect2(origin+Vector2.DOWN*(row-EngineBoard.VISIBLE_TOP)*cell,Vector2(width,cell))
    draw_rect(band,Color("d2fcff",0.18))
 if data.get("completed", false):
  draw_rect(Rect2(origin, Vector2(width, height)), Color(0.02, 0.035, 0.06, 0.65))
  draw_string(font, origin + Vector2(0, height / 2), "40 CLEARED", HORIZONTAL_ALIGNMENT_CENTER, width, mini(22, floori(width / 7)), Color("78d9c3"))
 elif not data.get("alive", true):
  draw_rect(Rect2(origin, Vector2(width, height)), Color(0.02, 0.035, 0.06, 0.8))
  draw_string(font, origin + Vector2(0, height / 2), "TOPPED OUT", HORIZONTAL_ALIGNMENT_CENTER, width, mini(21, floori(width / 7)), Color("ff9dba"))
