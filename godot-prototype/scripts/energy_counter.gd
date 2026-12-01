extends Button

const Seeds = preload("res://scripts/journey_seeds.gd")

@export var display_only := false

func _ready() -> void:
	if display_only:
		$EnergyPlus.hide()

func watch_seeds(wallet: Seeds, profile_id: String) -> void:
	var refresh := _refresh_seeds.bind(wallet, profile_id)
	%SeedTimer.timeout.connect(refresh)
	refresh.call()
	%SeedTimer.start()

func _refresh_seeds(wallet: Seeds, profile_id: String) -> void:
	var at := Seeds.now()
	var count := wallet.count(profile_id, at)
	var seconds := wallet.seconds_to_next(profile_id, at)
	%SeedCount.text = str(count)
	var refilling := seconds > 0
	%SeedRefill.visible = refilling
	if refilling:
		%SeedRefill.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	var details := "已满" if seconds == 0 else "%d 分 %d 秒后恢复 1 点" % [seconds / 60, seconds % 60]
	accessibility_name = "体力 %d 点，自然恢复上限 %d 点，%s" % [count, wallet.max_seeds, details]
	if not display_only:
		accessibility_name += "，查看恢复详情"
