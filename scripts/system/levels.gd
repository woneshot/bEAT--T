extends GridContainer

signal changed(brightness: int, volume: int)


func _ready() -> void:
	$Brightness.value_changed.connect(_on_changed)
	$Volume.value_changed.connect(_on_changed)


func configure(brightness: int, volume: int) -> void:
	$Brightness.set_value_no_signal(brightness)
	$Volume.set_value_no_signal(volume)
	_refresh()


func _on_changed(_value: float) -> void:
	_refresh()
	changed.emit(int($Brightness.value), int($Volume.value))


func _refresh() -> void:
	$LightValue.text = "%d%%" % $Brightness.value
	$SoundValue.text = "%d%%" % $Volume.value
