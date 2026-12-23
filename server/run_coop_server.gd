extends SceneTree
## Development / staging launcher for the authoritative co-op room server.
##
## Usage:
##   Godot --headless --path . --script res://server/run_coop_server.gd -- --port 28700
##   Godot --headless --path . --script res://server/run_coop_server.gd -- --room-code A1B2C3
##
## Adds the server node as /root/CoopNet so the RPC path matches clients
## ("CoopNet" relative to the MultiplayerAPI root path "/root"). The exported
## Linux headless build runs res://server/server_entry.tscn instead, whose root
## node is also named "CoopNet" and carries the same script.

const ServerScript = preload("res://server/coop_server.gd")


func _initialize() -> void:
	_boot.call_deferred()


func _boot() -> void:
	# The root Window only joins the tree after the first frame; a node added
	# before that is not RPC-addressable.
	await process_frame
	var server := Node.new()
	server.name = "CoopNet"
	server.set_script(ServerScript)
	root.add_child(server)
