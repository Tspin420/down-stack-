extends SceneTree

const Main = preload("res://scripts/main.gd")
var checks = 0
var failures = 0

# The UI must handle asynchronous success, failure and cancellation without
# needing live credentials or making service requests in the regression suite.
class FakeOnlineSession extends "res://scripts/session.gd":
 var requested_code = ""
 var pending = false
 var requests = 0
 var cancels = 0
 var immediate_error = OK

 func _ready():
  set_process(false)
  set_physics_process(false)

 func local_id() -> int:
  return 1 if hosting else 2

 func host_eos() -> Error:
  requests += 1
  transport_kind = "eos"
  hosting = true
  pending = true
  connection_status.emit("Creating your room…")
  return immediate_error

 func join_eos(code: String) -> Error:
  requests += 1
  requested_code = code
  transport_kind = "eos"
  hosting = false
  pending = true
  connection_status.emit("Connecting to your friend…")
  return immediate_error

 func finish():
  pending = false
  online = true
  room_code = "DS8-ABCDEFGHJKLM"
  if hosting: room_created.emit(room_code)
  lobby_updated.emit()

 func _broadcast_lobby():
  lobby_updated.emit()

 func close_session(message: String = ""):
  cancels += 1
  pending = false
  online = false
  hosting = false
  running = false
  transport_kind = "local"
  room_code = ""
  roster.clear()
  closed.emit(message)

func check(value: bool,message: String):
 checks += 1
 if not value:
  failures += 1
  printerr("FAIL: "+message)

func settle():
 await process_frame
 await process_frame

func _initialize(): run.call_deferred()

func run():
 var app = Main.new()
 root.add_child(app)
 app.set_physics_process(false)
 await settle()
 app.room.free()
 var fake = FakeOnlineSession.new()
 fake.name = "Session"
 app.room = fake
 app.add_child(fake)
 fake.lobby_updated.connect(app._refresh_lobby)
 fake.closed.connect(app._closed)
 fake.connection_status.connect(app._connection_status)
 fake.room_created.connect(app._room_created)

 app.eos_supported = true
 app.network_transport.select(0)
 app._network()
 await settle()
 check(app.room_code_field.visible and not app.address_field.visible and not app.network_port_row.visible,"Online asks for a room code and hides IP/port controls")
 check(app.host_button.text == "Create room" and app.join_button.text == "Join room","Online actions use room labels")
 check(not app.host_button.disabled and root.gui_get_focus_owner() == app.host_button,"available online play focuses Create room")
 app.room_code_field.text = " "
 app._join()
 check(app.mode == "network" and fake.requests == 0 and app.status.text.contains("room code"),"empty code is rejected before contacting the service")
 app.room_code_field.text = " ds8-abcdefghjklm "
 app._join()
 await settle()
 check(fake.requested_code == "DS8-ABCDEFGHJKLM" and app.mode == "connecting","join normalizes pasted code and waits for the session")
 check(app.network_transport.disabled and app.host_button.disabled and app.join_button.disabled and not app.room_code_field.editable,"pending online request locks conflicting connection controls")
 check(app.status.text == "Connecting to your friend…" and root.gui_get_focus_owner() == app.cancel_connect_button,"async progress remains visible with Cancel focused")
 fake.close_session("Room found, but the host connection timed out. Both players should use the latest test build, then create a new room.")
 await settle()
 check(app.mode == "network" and app.room_code_field.text == " ds8-abcdefghjklm " and app.status.text.contains("host connection timed out"),"failed join preserves the code and actionable timeout error for retry")
 check(not app.network_transport.disabled and app.room_code_field.editable,"failed join restores the controls")
 app._join()
 app._cancel_connection()
 await settle()
 check(not fake.pending and app.mode == "network" and app.status.text == "Connection canceled.","Cancel closes an in-flight online join and returns to Network")
 app._host()
 check(fake.pending and app.mode == "connecting" and not app.lobby.visible,"hosting waits for service readiness before showing a lobby")
 app._cancel_connection()
 check(not fake.pending and app.mode == "network","Cancel also closes in-flight online hosting")
 fake.immediate_error = ERR_UNAVAILABLE
 app._host()
 await settle()
 check(app.mode == "network" and not fake.pending and app.status.text.contains("Could not start"),"synchronous online setup failure returns to Network with an error")
 fake.immediate_error = OK
 app._host()
 fake.finish()
 await settle()
 check(app.mode == "lobby" and app.lobby_title.text == "Online room","successful room creation opens the online lobby")
 check(app.room_code_row.visible and app.room_code_display.text == "DS8-ABCDEFGHJKLM" and not app.copy_code_button.disabled,"host gets a selectable room code and copy action")
 check(app.spectator_banner.visible and app.start_button.disabled,"online host is a spectator until adding a player")
 fake.close_session()
 await settle()
 check(app.mode == "home" and not app.room_code_row.visible and app.room_code_display.text.is_empty(),"closing a room clears the displayed code")
 app._network()
 app._join()
 fake.finish()
 await settle()
 check(app.mode == "lobby" and not app.start_button.visible and app.room_code_row.visible,"successful joining opens the client lobby with code and no host actions")
 fake.close_session()
 app._network()
 app.address_field.text = "192.168.1.20"
 app.network_transport.select(1)
 app._select_network_transport(1)
 check(app.address_field.visible and app.network_port_row.visible and not app.room_code_field.visible,"LAN selection restores direct address and port controls")
 check(app.address_field.text == "192.168.1.20" and app.room_code_field.text == " ds8-abcdefghjklm ","switching connection types retains both inputs")
 app.eos_supported = false
 app.network_transport.select(0)
 app._select_network_transport(0)
 var request_count = fake.requests
 app._host()
 check(app.host_button.disabled and app.join_button.disabled and fake.requests == request_count,"build without online support cannot initiate service calls")
 check(app.network_hint.text.contains("development build") and app.network_hint.text.contains("LAN"),"missing online support explains the available fallback")
 app.network_transport.select(1)
 app._select_network_transport(1)
 check(not app.host_button.disabled and not app.join_button.disabled,"LAN remains usable when online support is missing")
 app._set_fullscreen(false)
 await create_timer(0.12).timeout
 app.free()
 await create_timer(0.1).timeout
 print("EOS MENU TESTS: %d checks, %d failures"%[checks,failures])
 quit(1 if failures else 0)
