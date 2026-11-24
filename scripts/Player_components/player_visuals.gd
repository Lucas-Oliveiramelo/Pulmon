
extends Node

var player: CharacterBody2D = null
var anim_sprite: AnimatedSprite2D = null
var visual_rect: ColorRect = null
var heal_flash_timer: float = 0.0


## Captura as referências visuais do jogador (AnimatedSprite2D e ColorRect de debug).
func setup(p_player: CharacterBody2D) -> void:
	player = p_player
	anim_sprite = player.get_node_or_null("AnimatedSprite2D")
	visual_rect = player.get_node_or_null("ColorRect")


## Dispara um breve brilho esverdeado no sprite ao utilizar o tônico de cura.
func trigger_heal_flash(duration: float = 0.18) -> void:
	heal_flash_timer = duration


## Sincroniza direção da hitbox, espelhamento de sprites, modulação de status e animação ativa.
func update_visuals(delta: float) -> void:
	player.combat.update_attack_direction()
	
	if heal_flash_timer > 0.0:
		heal_flash_timer = max(heal_flash_timer - delta, 0.0)
	
	var rubber_art := player.get_node_or_null("RubberHoseArt")
	if rubber_art:
		rubber_art.scale.x = float(player.facing_direction)
	
	if not anim_sprite or not anim_sprite.sprite_frames:
		return
	
	anim_sprite.flip_h = (player.facing_direction < 0)
	_apply_status_modulate()
	_play_state_animation()


## Define a tonalidade do sprite de acordo com cura, invencibilidade/dano ou exaustão.
func _apply_status_modulate() -> void:
	if heal_flash_timer > 0.0:
		anim_sprite.modulate = Color(0.65, 1.65, 0.75, 1.0)
	elif player.movement.is_invincible or player.movement.hurt_timer > 0.0:
		anim_sprite.modulate = Color(1.5, 1.5, 1.5, 0.7)
	elif player.stats.is_exhausted:
		anim_sprite.modulate = Color("#9e7b76")
	else:
		anim_sprite.modulate = Color.WHITE


## Seleciona e reproduz a animação correspondente ao estado atual da máquina de estados.
func _play_state_animation() -> void:
	var target_anim := "idle"
	match player.current_state:
		player.State.RUN:
			target_anim = "run"
		player.State.JUMP, player.State.FALL:
			target_anim = "jump"
		player.State.WALL_CLIMB:
			target_anim = "climb"
		player.State.DASH:
			target_anim = "dash"
		player.State.HURT, player.State.KNOCKBACK:
			if anim_sprite.sprite_frames.has_animation("hurt"):
				target_anim = "hurt"
		player.State.ATTACK:
			if player.combat.is_special_attacking and anim_sprite.sprite_frames.has_animation("special"):
				target_anim = "special"
			elif player.combat.is_heavy_attacking and anim_sprite.sprite_frames.has_animation("heavy_attack"):
				target_anim = "heavy_attack"
			else:
				target_anim = "attack"
	
	# Fallback para variações de nome da animação de escalada
	if not anim_sprite.sprite_frames.has_animation(target_anim) and player.current_state == player.State.WALL_CLIMB:
		for candidate in ["Climb", "CLIMB", "climp", "Climp"]:
			if anim_sprite.sprite_frames.has_animation(candidate):
				target_anim = candidate
				break
	
	if anim_sprite.sprite_frames.has_animation(target_anim):
		if anim_sprite.animation != target_anim or not anim_sprite.is_playing():
			anim_sprite.play(target_anim)
