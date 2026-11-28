extends SceneTree

# No real credential or guest login is used. This exercises the SDK's native
# platform lifecycle; EOS_Initialize must outlive individual online rooms.
var assertions := 0
var failures := 0

func check(condition: bool, label: String):
 assertions += 1
 if not condition:
  failures += 1
  print("FAIL: " + label)

func _init():
 if not ClassDB.class_exists("DownstackEOS"):
  print("EOS native lifecycle SKIP: native bridge is not installed.")
  quit()
  return
 var bridge = ClassDB.instantiate("DownstackEOS")
 check(bridge != null, "native class registration")
 if bridge == null:
  quit(1)
  return
 check(bridge.get_members().is_empty(), "starts with no members")
 var cache_path = ProjectSettings.globalize_path("user://eos-native-smoke")
 check(bridge.initialize({}, cache_path) == ERR_UNCONFIGURED, "reject missing configuration")
 check(bridge.login_guest("Guest") == ERR_UNCONFIGURED, "reject login before initialization")
 check(bridge.create_room("DS8-AAAAAAAAAAAA") == ERR_UNCONFIGURED, "reject room before initialization")
 check(bridge.send_packet("invalid", PackedByteArray([1]), 0, true) == ERR_UNCONFIGURED, "reject send before initialization")
 # Deliberately invalid service credentials: platform creation does not sign in
 # or create a backend account. Never substitute the real client secret here.
 var config = {
  "product_id": "00000000000000000000000000000000",
  "sandbox_id": "00000000000000000000000000000000",
  "deployment_id": "00000000000000000000000000000000",
  "client_id": "not-a-real-client",
  "client_secret": "not-a-real-secret",
 }
 for cycle in 2:
  check(bridge.initialize(config, cache_path) == OK, "platform initialization cycle %d" % cycle)
  check(bridge.initialize(config, cache_path) == ERR_ALREADY_IN_USE, "duplicate initialization rejected")
  bridge.tick()
  bridge.close()
  bridge.close()
  bridge.tick()
  check(bridge.get_local_user_id().is_empty() and bridge.get_host_user_id().is_empty(), "identity cleared after close")
  check(bridge.get_members().is_empty(), "members cleared after close")
 bridge = null
 if failures == 0:
  print("EOS native lifecycle PASS: %d assertions" % assertions)
 quit(1 if failures else 0)
