# gdlint: disable=max-public-methods
extends Node

## Arquivo de progresso. user:// e a pasta de dados do jogo no sistema do
## jogador (no Linux, ~/.local/share/godot/app_userdata/BallisticVector).
const SAVE_PATH := "user://progresso.cfg"
## Por caminho: este autoload compila antes do cache de classes globais.
const CosmeticsData := preload("res://scripts/cosmetics.gd")
const AchievementsData := preload("res://scripts/achievements.gd")
## Versao 2: flags de primeira vez (story_seen, tutorial_skipped). So documenta o
## formato: o load decide pela presenca da chave, nao pela versao.
const SAVE_VERSION := 2
## Kit de emergencia: municao gratis quando a crianca fica sem bala e sem ouro
## para comprar (senao ela fica presa, sem poder jogar nem comprar).
const EMERGENCY_AMMO := 8
const CHEAPEST_AMMO_PRICE := 10

# ── Recursos do jogador ──────────────────────────────────────────────
var money: int = 150
## Latao: moeda da Oficina da Ada (camuflagens, rastros, bandeiras).
const BRASS_PER_WIN := 100
var brass: int = 0
var owned: Dictionary = {}
var equipped: Dictionary = {"camo": "camo_original", "trail": "trail_smoke", "flag": "flag_none"}
## Paginas do Caderno da Ada que a crianca ja abriu (id -> true).
var notebook_seen: Dictionary = {}
## Selos do caderno ja conquistados (id -> true) e contadores que levam a eles.
var achievements: Dictionary = {}
var stats: Dictionary = {"lab_shots": 0, "chiefs": {}}
var _badge_toast: CanvasLayer
var ammo_inventory: Dictionary = {"Enferrujada": 12, "Perfurante": 3}

# ── Estado de jogo ───────────────────────────────────────────────────
## Modo Professor: libera todas as bases e abre a "conta" da parabola por padrao,
## para o professor ir direto a licao que quer mostrar em aula.
var teacher_mode: bool = false
## Laboratorio: arena sem inimigos, municao infinita e tabela de pontos.
var lab_mode: bool = false
## Mundo escolhido no Laboratorio (chave de Campaign.LAB_WORLDS).
var lab_world: String = "earth"
## Arena de pratica do tutorial (chefe com 1 HP). Transitoria, como lab_mode:
## nunca vai para o save e precisa ser zerada em toda saida da pratica.
var practice_mode: bool = false
## De onde o tutorial foi aberto: "menu" (botao TUTORIAL) ou "first_run".
## Qualquer outro valor vale como "first_run". Transitoria.
var tutorial_origin: String = "first_run"
## Flags de primeira vez. So as funcoes mark_* escrevem nelas.
## Enredo de abertura visto ou pulado.
var story_seen: bool = false
## O jogador derrubou o chefe da arena de pratica (fim do tutorial modal). Ate a
## versao 1 do save, a mesma chave dizia "viu o tutorial falado da Alpha 1".
var tutorial_done: bool = false
## O jogador saiu do tutorial na primeira vez: ele nao reabre sozinho.
var tutorial_skipped: bool = false
## Acessibilidade: a Ada fala em voz alta, e as falas e o caderno usam letra maior.
var narration: bool = false
var big_text: bool = false
## Duelo: "pvp" (dois jogadores no mesmo teclado) ou "ada" (contra a Ada).
var duel_mode: String = "pvp"
## Dificuldade da Ada no duelo: "easy", "medium" ou "hard".
var duel_level: String = "medium"
## A Ada ja apresentou o mapa de guerra.
var map_intro_done: bool = false
## A tela de vitoria ja apareceu: depois dela o mapa continua aberto (para a
## ilha bonus e para rejogar fases atras de estrelas).
var victory_seen: bool = false
var player_armor: float = 100.0
var max_player_armor: float = 100.0
var current_base_id: String = "Base_A"
var current_stage: int = 0
## Base conquistada agora ha pouco: o mapa anima o barquinho na rota dela.
var just_conquered: String = ""

# ── Progressão das bases ─────────────────────────────────────────────
# "stars" guarda o melhor resultado (0 a 3) de cada fase; o conteudo de cada
# fase (licao, cenario, desafios) mora em scripts/campaign.gd. "bonus" = base
# opcional: nao conta para a vitoria final.
var bases: Dictionary = _fresh_bases()
## Onde o progresso e salvo. BV_SAVE_PATH troca o arquivo: os testes usam isso
## para nunca tocar no save real de quem joga na mesma maquina.
var save_path := SAVE_PATH


func _ready() -> void:
	# Por caminho, e nao pelo nome da classe: autoloads compilam antes de o cache
	# de classes existir numa importacao do zero.
	var ui_theme: Script = load("res://scripts/ui/ui_theme.gd")
	ui_theme.apply_fonts(ThemeDB.get_project_theme())
	_badge_toast = load("res://scripts/ui/achievement_toast.gd").new()
	add_child(_badge_toast)
	if OS.has_environment("BV_SAVE_PATH"):
		save_path = OS.get_environment("BV_SAVE_PATH")
	load_game()


static func _fresh_bases() -> Dictionary:
	return {
		"Base_A": _base("Base Alpha", 3),
		"Base_B": _base("Base Bravo", 3),
		"Base_C": _base("Base Charlie", 3),
		"Base_D": _base("Base Delta", 3),
		"Base_E": _base("Base Echo", 3),
		"Base_F": _base("Base Foxtrot", 3),
		"Base_N": _base("Base Norte", 3),
		"Base_Z": _base("Ilha Invertida", 2, true),
	}


static func _base(display_name: String, stages: int, bonus: bool = false) -> Dictionary:
	var stars := []
	stars.resize(stages)
	stars.fill(0)
	return {
		"name": display_name,
		"stages_cleared": 0,
		"total_stages": stages,
		"stars": stars,
		"bonus": bonus,
	}


# ── Métodos auxiliares ───────────────────────────────────────────────


func get_base_data(base_id: String) -> Dictionary:
	return bases.get(base_id, {})


func update_base_cleared(base_id: String, stages_cleared: int) -> void:
	if bases.has(base_id):
		var before: int = bases[base_id]["stages_cleared"]
		bases[base_id]["stages_cleared"] = stages_cleared
		if stages_cleared >= bases[base_id]["total_stages"] and before < stages_cleared:
			just_conquered = base_id
		save_game()


## Guarda so o melhor resultado: refazer uma fase nunca tira estrela.
func record_stars(base_id: String, stage: int, stars: int) -> void:
	if not bases.has(base_id):
		return
	var list: Array = bases[base_id].get("stars", [])
	if stage >= 0 and stage < list.size():
		list[stage] = maxi(list[stage], stars)
	bases[base_id]["stars"] = list
	save_game()


func total_stars() -> int:
	var total := 0
	for base_id in bases:
		for n in bases[base_id].get("stars", []):
			total += n
	return total


func max_stars() -> int:
	var total := 0
	for base_id in bases:
		total += 3 * int(bases[base_id]["total_stages"])
	return total


func is_base_complete(base_id: String) -> bool:
	var data = get_base_data(base_id)
	return data.get("stages_cleared", 0) >= data.get("total_stages", 3)


## Uma base abre quando a anterior e conquistada (os capitulos seguem em
## ordem), ou sempre, no Modo Professor. A ilha bonus abre junto com a Foxtrot,
## para nao ficar escondida atras do fim da campanha.
func is_base_unlocked(base_id: String) -> bool:
	if teacher_mode:
		return true
	if base_id == "Base_Z":
		return is_base_complete("Base_E")
	var ids := bases.keys()
	var i := ids.find(base_id)
	return i <= 0 or is_base_complete(ids[i - 1])


## A vitoria final pede as bases da campanha; a ilha bonus e opcional.
func are_all_bases_complete() -> bool:
	for base_id in bases:
		if not bases[base_id].get("bonus", false) and not is_base_complete(base_id):
			return false
	return true


func reset_armor() -> void:
	player_armor = max_player_armor


## Sem municao nenhuma e sem ouro para a mais barata: entrega o kit e devolve
## true (para a tela avisar). Chamado ao entrar no mapa.
func grant_emergency_ammo() -> bool:
	var total := 0
	for n in ammo_inventory.values():
		total += int(n)
	if total > 0 or money >= CHEAPEST_AMMO_PRICE:
		return false
	ammo_inventory["Enferrujada"] = EMERGENCY_AMMO
	save_game()
	return true


func total_ammo() -> int:
	var total := 0
	for n in ammo_inventory.values():
		total += int(n)
	return total


# ── Salvar e carregar ────────────────────────────────────────────────


func save_game() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SAVE_VERSION)
	cfg.set_value("player", "money", money)
	cfg.set_value("player", "ammo", ammo_inventory)
	cfg.set_value("player", "teacher_mode", teacher_mode)
	cfg.set_value("player", "brass", brass)
	cfg.set_value("player", "owned", owned)
	cfg.set_value("player", "equipped", equipped)
	cfg.set_value("player", "notebook_seen", notebook_seen)
	cfg.set_value("player", "achievements", achievements)
	cfg.set_value("player", "stats", stats)
	cfg.set_value("player", "tutorial_done", tutorial_done)
	cfg.set_value("player", "story_seen", story_seen)
	cfg.set_value("player", "tutorial_skipped", tutorial_skipped)
	cfg.set_value("player", "map_intro_done", map_intro_done)
	cfg.set_value("player", "victory_seen", victory_seen)
	cfg.set_value("player", "narration", narration)
	cfg.set_value("player", "big_text", big_text)
	for base_id in bases:
		cfg.set_value(base_id, "stages_cleared", bases[base_id]["stages_cleared"])
		cfg.set_value(base_id, "stars", bases[base_id]["stars"])
	var err := cfg.save(save_path)
	if err != OK:
		push_warning("Nao foi possivel salvar o progresso (erro %d)" % err)


## Carrega campo a campo, com o valor atual como padrao: um save antigo (sem
## bases novas, por exemplo) abre sem quebrar.
func load_game() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	money = int(cfg.get_value("player", "money", money))
	var ammo = cfg.get_value("player", "ammo", ammo_inventory)
	if ammo is Dictionary:
		for k in ammo:
			ammo_inventory[k] = int(ammo[k])
	teacher_mode = _read_flag(cfg, "teacher_mode", teacher_mode)
	brass = int(cfg.get_value("player", "brass", brass))
	var own = cfg.get_value("player", "owned", owned)
	if own is Dictionary:
		owned = own
	var ach = cfg.get_value("player", "achievements", achievements)
	if ach is Dictionary:
		achievements = ach
	var st = cfg.get_value("player", "stats", stats)
	if st is Dictionary:
		for k in st:
			stats[k] = st[k]
	var seen = cfg.get_value("player", "notebook_seen", notebook_seen)
	if seen is Dictionary:
		notebook_seen = seen
	var eq = cfg.get_value("player", "equipped", equipped)
	if eq is Dictionary:
		for k in eq:
			equipped[k] = str(eq[k])
	tutorial_done = _read_flag(cfg, "tutorial_done", tutorial_done)
	map_intro_done = _read_flag(cfg, "map_intro_done", map_intro_done)
	victory_seen = _read_flag(cfg, "victory_seen", victory_seen)
	narration = _read_flag(cfg, "narration", narration)
	big_text = _read_flag(cfg, "big_text", big_text)
	for base_id in bases:
		var total: int = bases[base_id]["total_stages"]
		var cleared := int(cfg.get_value(base_id, "stages_cleared", 0))
		bases[base_id]["stages_cleared"] = clampi(cleared, 0, total)
		var stars = cfg.get_value(base_id, "stars", [])
		if stars is Array:
			var list: Array = bases[base_id]["stars"]
			for i in range(mini(list.size(), stars.size())):
				list[i] = clampi(int(stars[i]), 0, 3)
	# Depois do laco das bases: a regra do veterano depende das estrelas do arquivo.
	_load_onboarding(cfg)


## Flags de primeira vez. Save sem `story_seen` e anterior ao enredo: quem ja
## jogava (estrelas ou o tutorial antigo) nao e mandado de volta para a abertura.
## O Modo Professor pode ter estrelas sem nunca ter feito o tutorial: fica
## `tutorial_skipped`, para o tutorial tambem nao abrir sozinho.
func _load_onboarding(cfg: ConfigFile) -> void:
	if cfg.has_section_key("player", "story_seen"):
		story_seen = _read_flag(cfg, "story_seen", false)
		tutorial_skipped = _read_flag(cfg, "tutorial_skipped", false)
		return
	var veteran := total_stars() > 0 or tutorial_done
	story_seen = veteran
	tutorial_skipped = veteran and not tutorial_done


## So aceita bool: um save editado a mao ("sim", 1) cai no padrao sem erro.
static func _read_flag(cfg: ConfigFile, key: String, default: bool) -> bool:
	var value = cfg.get_value("player", key, default)
	return value if value is bool else default


## Proximo passo da primeira vez: "story", "tutorial" ou "" (direto ao mapa).
## Ponto unico que decide o fluxo; o menu e os testes usam so ela.
func next_onboarding() -> String:
	if not story_seen:
		return "story"
	if not tutorial_done and not tutorial_skipped:
		return "tutorial"
	return ""


func mark_story_seen() -> void:
	story_seen = true
	save_game()


## Chefe da pratica derrubado: concluir apaga um "pulei" anterior.
func mark_tutorial_done() -> void:
	tutorial_done = true
	tutorial_skipped = false
	save_game()


## Sair do tutorial nunca desfaz uma conclusao.
func mark_tutorial_skipped() -> void:
	if tutorial_done:
		return
	tutorial_skipped = true
	save_game()


## Comeca a campanha do zero (botao do menu, com confirmacao).
func reset_progress() -> void:
	money = 150
	brass = 0
	owned = {}
	equipped = {"camo": "camo_original", "trail": "trail_smoke", "flag": "flag_none"}
	notebook_seen = {}
	achievements = {}
	stats = {"lab_shots": 0, "chiefs": {}}
	victory_seen = false
	ammo_inventory = {"Enferrujada": 12, "Perfurante": 3}
	bases = _fresh_bases()
	just_conquered = ""
	save_game()


## Da o selo (uma vez so) e mostra a faixa. Devolve true se era novo.
func unlock_achievement(id: String) -> bool:
	if achievements.has(id):
		return false
	achievements[id] = true
	save_game()
	var data: Dictionary = AchievementsData.item(id)
	if _badge_toast and not data.is_empty():
		_badge_toast.show_badge(data.name)
	return true


## Chefe derrubado: conta cada base uma vez para o selo dos sete chefes.
func record_chief(base_id: String) -> void:
	var chiefs: Dictionary = stats.get("chiefs", {})
	chiefs[base_id] = true
	stats["chiefs"] = chiefs
	unlock_achievement("chief")
	if chiefs.size() >= 7:
		unlock_achievement("chiefs_all")
	save_game()


func owns(item_id: String) -> bool:
	return owned.has(item_id) or CosmeticsData.item(item_id).get("price", 1) == 0


## Compra um item da oficina; devolve false se o item nao existe no catalogo
## ou se nao tem latao.
func buy_cosmetic(item_id: String) -> bool:
	var item: Dictionary = CosmeticsData.item(item_id)
	if item.is_empty():
		return false
	var price: int = item.get("price", 0)
	if owns(item_id):
		return true
	if brass < price:
		return false
	brass -= price
	owned[item_id] = true
	save_game()
	unlock_achievement("workshop")
	return true


func equip(slot: String, item_id: String) -> void:
	if owns(item_id):
		equipped[slot] = item_id
		save_game()


func has_progress() -> bool:
	return total_stars() > 0
