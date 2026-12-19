extends Node

# Drive the release's menu. Start the guest after the host has shared its code,
# or pass the same fresh, private --room-file= path to both test processes.
var app
var as_host = false
var lan = false
var shared_file = ""
var deadline = 0
var stopped = false
var requested = false
var added = false
var match_started = false
var verified_at = 0
var ready_published = false

func run(main,host: bool,args: PackedStringArray):
 app = main
 as_host = host
 var port = 42970
 for arg in args:
  if arg == "--room-check-lan": lan = true
  if arg.begins_with("--room-file="): shared_file = arg.trim_prefix("--room-file=")
  if arg.begins_with("--room-check-port="): port = int(arg.trim_prefix("--room-check-port="))
 print("ROOM CHECK: menu ready ",Time.get_ticks_msec()," ms")
 app.room.closed.connect(_closed)
 app._choose_network(as_host)
 app.network_transport.select(1 if lan else 0)
 app.network_transport.item_selected.emit(app.network_transport.selected)
 app.port_field.value = port
 if lan and as_host: app.room.net.set_bind_ip("127.0.0.1")
 if lan: app.address_field.text = "127.0.0.1"
 deadline = Time.get_ticks_msec()+120000
 if as_host:
  requested = true
  app.host_button.pressed.emit()
 elif shared_file.is_empty():
  # For two separate PCs, paste the host's code in the normal menu.
  app.join_button.pressed.connect(_record_join)

func _record_join():
 if requested: _finish(false,"A second join attempt was required.")
 requested = true

func _process(_dt):
 if app == null or stopped: return
 var now = Time.get_ticks_msec()
 if now > deadline:
  _finish(false,"First-attempt menu check timed out.")
  return
 if not as_host and not requested and not shared_file.is_empty() and FileAccess.file_exists(shared_file):
  var value = FileAccess.get_file_as_string(shared_file).strip_edges()
  if (lan and value == "LAN") or (not lan and app.room.EOSPeer.valid_code(value)):
   app.room_code_field.text = value
   requested = true
   print("ROOM CHECK: ready file read, requesting join ",now," ms")
   app.join_button.pressed.emit()
 if requested and app.mode == "network" and not app.status.text.is_empty():
  _finish(false,app.status.text)
  return
 if app.mode == "lobby":
  if as_host and not ready_published:
   ready_published = true
   if not shared_file.is_empty():
    var f = FileAccess.open(shared_file,FileAccess.WRITE)
    if f == null:
     _finish(false,"Could not write the room handoff file.")
     return
    f.store_line("LAN" if lan else app.room.room_code)
    f.close()
   print("ROOM CHECK: Host ready; guest may join.")
  if not added:
   added = true
   print("ROOM CHECK: admitted, requesting seat ",now," ms")
   app.add_button.pressed.emit()
  if as_host and app.room.roster.size() == 2 and app.room.screens == 2 and not match_started:
   match_started = true
   print("ROOM CHECK: starting match ",now," ms")
   app.neon_lobby.start_action.pressed.emit()
 if app.mode == "game" and app.room.running and app.countdown <= 0:
  for p in app.room.roster:
   if p.owner != app.room.local_id() and app.room.states.get(p.id,{}).has("grid"):
    if verified_at == 0:
     verified_at = now
     print("ROOM CHECK: Received remote board.")
    if not as_host and now-verified_at > 1000:
     _finish(true,"Guest joined on the first attempt and received the host board.")
     return
  if as_host and verified_at > 0 and app.room.ready_peers.is_empty():
   _finish(true,"Host admitted the guest and received the guest board.")

func _closed(message: String):
 if not stopped: _finish(false,message if not message.is_empty() else "Session ended early.")

func _finish(ok: bool,message: String):
 if stopped: return
 stopped = true
 print(("ROOM CHECK PASS: " if ok else "ROOM CHECK FAIL: ")+message)
 if app.room.online: app.room.close_session()
 app.request_exit(0 if ok else 1)
