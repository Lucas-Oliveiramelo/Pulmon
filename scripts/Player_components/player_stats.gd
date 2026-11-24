extends Node

# ==============================================================================
# ATRIBUTOS BASE E REGRAS DE FÔLEGO
# ==============================================================================
@export_group("Atributos Base")
@export var max_hp: float = 100.0
@export var max_breath: float = 100.0
@export var max_special: float = 100.0

@export_group("Fôlego e Exaustão")
@export var breath_regen_rate: float = 35.0
@export var breath_regen_delay: float = 0.6
@export var exhaustion_duration: float = 1.5
@export var exhaustion_speed_multiplier: float = 0.5

const COST_DASH: float = 20.0
const COST_HEAVY_ATTACK: float = 15.0
const COST_LIGHT_ATTACK: float = 8.0
const COST_JUMP: float = 10.0

var hp: float = 100.0
var breath: float = 100.0
var special: float = 0.0

var breath_delay_timer: float = 0.0
var exhaustion_timer: float = 0.0
var is_exhausted: bool = false
var dyspnea_timer: float = 0.0
var suffocation_timer: float = 0.0

var player: CharacterBody2D = null


## Vincula o componente ao jogador e inicializa os recursos base sincronizados com o RunManager.
func setup(p_player: CharacterBody2D) -> void:
	player = p_player
	hp = max_hp
	breath = max_breath
	special = 0.0
	refresh_stats_from_run_manager(false)
	hp = max_hp
	breath = max_breath


## Decrementa os temporizadores de efeitos negativos (dispneia e sufocamento).
func update_timers(delta: float) -> void:
	if dyspnea_timer > 0.0:
		dyspnea_timer = max(dyspnea_timer - delta, 0.0)
	if suffocation_timer > 0.0:
		suffocation_timer = max(suffocation_timer - delta, 0.0)


## Atualiza regeneração passiva de especial, recuperação de fôlego e término da exaustão.
func update_resources(delta: float) -> void:
	if special < max_special:
		var regen_speed: float = 1.0 + RunManager.bonus_special_regen
		special = min(special + regen_speed * delta, max_special)
		player.special_changed.emit(special, max_special)
	
	if is_exhausted:
		exhaustion_timer -= delta
		if exhaustion_timer <= 0.0:
			is_exhausted = false
	
	if breath_delay_timer > 0.0:
		breath_delay_timer = max(breath_delay_timer - delta, 0.0)
	elif suffocation_timer <= 0.0:
		var effective_max: float = get_effective_max_breath()
		if breath < effective_max:
			breath = min(breath + breath_regen_rate * delta, effective_max)
			player.breath_changed.emit(breath, effective_max, is_exhausted)


## Retorna o teto atual de fôlego (reduzido em 30% quando sob efeito de dispneia).
func get_effective_max_breath() -> float:
	return max_breath * 0.7 if dyspnea_timer > 0.0 else max_breath


## Consome fôlego para ações (pulo, ataque, dash) e ativa exaustão caso chegue a zero.
func consume_breath(amount: float) -> bool:
	if is_exhausted or breath < amount:
		return false
	
	breath = max(breath - amount, 0.0)
	breath_delay_timer = breath_regen_delay
	
	if breath <= 0.0:
		is_exhausted = true
		exhaustion_timer = exhaustion_duration
	
	player.breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)
	return true


## Subtrai vida do jogador, notifica a HUD e retorna true caso o HP tenha chegado a zero.
func apply_damage(amount: float) -> bool:
	hp = max(hp - amount, 0.0)
	player.hp_changed.emit(hp, max_hp)
	return hp <= 0.0


## Restaura uma quantidade de vida sem ultrapassar o máximo e atualiza o RunManager/HUD.
func heal(amount: float) -> void:
	hp = minf(hp + amount, max_hp)
	RunManager.player_current_hp = hp
	player.hp_changed.emit(hp, max_hp)


## Adiciona carga à barra de especial (ex: ao acertar inimigos).
func add_special(amount: float) -> void:
	special = min(special + amount, max_special)
	player.special_changed.emit(special, max_special)


## Consome toda a barra de especial, remove exaustão/dispneia e recupera o fôlego completo.
func consume_special_and_boost_breath() -> void:
	special = 0.0
	player.special_changed.emit(special, max_special)
	
	is_exhausted = false
	exhaustion_timer = 0.0
	dyspnea_timer = 0.0
	breath = get_effective_max_breath()
	player.breath_changed.emit(breath, breath, is_exhausted)


## Ativa o debuff de dispneia pela duração informada.
func apply_dyspnea(duration: float = 10.0) -> void:
	dyspnea_timer = duration
	breath = min(breath, get_effective_max_breath())
	player.breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)


## Ativa o debuff de sufocamento (bloqueia regeneração de fôlego) pela duração informada.
func apply_suffocation(duration: float = 5.0) -> void:
	suffocation_timer = duration


## Atualiza os tetos de HP, fôlego e especial somando os bônus de upgrades do RunManager.
func refresh_stats_from_run_manager(heal_bonus: bool = false) -> void:
	max_hp = 100.0 + RunManager.bonus_max_hp
	max_breath = 100.0 + RunManager.bonus_max_breath
	max_special = 100.0 + RunManager.bonus_max_special
	
	if heal_bonus:
		hp = min(hp + 10.0, max_hp)
		breath = min(breath + 10.0, get_effective_max_breath())
	
	player.hp_changed.emit(hp, max_hp)
	player.breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)
	player.special_changed.emit(special, max_special)
