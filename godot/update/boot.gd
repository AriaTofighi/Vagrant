extends Node

# The first scene. An update's installer runs from here instead of the game.
const Installer = preload("res://update/installer.gd")

func _ready() -> void:
	if Installer.INSTALL in OS.get_cmdline_user_args():
		Installer.install()
		get_tree().quit()
	else:
		get_tree().change_scene_to_file.call_deferred("res://practice.tscn")
