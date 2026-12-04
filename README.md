
# 🩺 PULMON (Versão Demo — Zona 1)

> **Roguelite de ação 2D em estilo *Rubber Hose* (anos 1930)** desenvolvido na **Godot Engine 4**. Assuma o papel de um médico de plantão em uma jornada anatômica pelos brônquios para erradicar infecções, coletar cápsulas e aprimorar seus equipamentos no Consultório.

## 👥 Equipe de Desenvolvimento

| Nome | Matrícula | 
| ----- | ----- | 
| **Lucas Fernando Melo de Oliveira** | `01932007` | 
| **José Vitor Carvalho Gomes da Silva** | `01930723` | 
| **João Victor Rodrigues dos Santos** | `01925261` | 

## 1. Visão do Produto

**Pulmon** combina o ritmo ágil de *roguelites* de plataforma e combate corpo a corpo com a direção de arte clássica das animações *rubber hose* da década de 1930 (paleta sépia, contornos de nanquim e efeitos sonoros caricatos).

### Pilares da Experiência

* **Exploração Procedural (Zona 1 — Brônquios):** Cada *run* gera um novo grafo de salas (Entrada, Corredores de Combate, Arquivo Médico, Sala do Antibiótico, Barreira de Muco e Foco da Infecção/Chefe) com validação automática de progressão.

* **Combate Tático e *Game Feel*:** Combo leve de 3 etapas, ataque forte, ataque especial, *dash* com *i-frames*, gerenciamento de fôlego (com debuffs de dispneia e sufocamento), *hitstop*, *screen shake* e números de dano flutuantes.

* **Meta-Progressão Persistente (Consultório):** Cápsulas coletadas durante as *runs* são salvas localmente e podem ser investidas no Consultório para upgrades permanentes (como dano do Bisturi e atributos base).

* **Acessibilidade e QoL:** Suporte completo a teclado e controle (gamepad), minimapa espacial em tempo real desenhado vetorialmente no estilo *rubber hose*, menu de opções persistente (volumes por *bus* e tela cheia) e guia de controles integrado à pausa.

## 2. Instruções para Execução Local (Passo a Passo)

### Opção A: Executar o Executável Portátil (Windows)

Ideal para demonstração rápida sem instalar a engine:

1. Baixe o arquivo `Pulmon_Demo.exe` na seção **Releases** do repositório (ou na pasta de build).

2. Execute o arquivo diretamente — todos os assets estão embutidos (*Embed PCK*).

### Opção B: Através do link de Deploy 

1. acesse o jogo através do link: https://joaovr28.github.io/Pulmon/

### Opção C: Executar via Código-Fonte (Godot Engine 4)

#### Pré-requisitos

* **Godot Engine 4.3+** (versão Standard / GDScript — testado na **Godot 4.7.2** com renderizador *OpenGL 3.3 Compatibility*).

* **Git** instalado para clonar o repositório.

#### Passo a Passo

1. **Clone o repositório:**

   ```
   git clone https://github.com/SEU-USUARIO/pulmon.git
   cd pulmon
   
   ```

2. **Importe o projeto na Godot:**

   * Abra o **Godot Project Manager**.

   * Clique em **Import** e selecione o arquivo `project.godot` na raiz da pasta clonada.

   * Clique em **Import & Edit**.

3. **Aguarde a importação inicial dos assets:**

   * A Godot importará automaticamente texturas, cenas e os arquivos de áudio (`.wav`/`.ogg`) presentes em `res://assets/audio/`.

4. **Verifique os Autoloads (Singletons):**

   * Em **Project → Project Settings → Globals → Autoload**, confirme que os seguintes scripts estão ativos:

     * `RunManager`

     * `GameFeel`

     * `AudioManager`

     * `GameMenus`

5. **Execute o jogo:**

   * Pressione **`F5`** (ou clique no ícone **Play** no canto superior direito). O jogo iniciará na tela de título (`res://scenes/ui/title_screen.tscn`).

#### Controles Padrão

| Ação | Teclado | Controle (Gamepad) | 
| ----- | ----- | ----- | 
| **Mover** | `A` / `D` | Analógico Esquerdo / D-Pad | 
| **Pular / Escalar Parede** | `Espaço` | `A` | 
| **Dash** | `Shift` | `B` ou `RB` | 
| **Ataque Leve / Forte** | `J` / `K` | `X` / `Y` | 
| **Ataque Especial** | `L` | `LB` + `RB` | 
| **Tônico (Cura)** | `H` / `Q` | `LB` | 
| **Interagir / Entrar na Porta** | `E` / `W` | `↑` ou `A` | 
| **Pausar** | `ESC` | `Start` | 

## 3. Arquitetura do Sistema

O projeto adota uma **arquitetura híbrida orientada a componentes e serviços globais (Autoloads)**, desacoplando a lógica do jogador, o estado persistente da *run*, o feedback audiovisual e a interface de usuário.

```
flowchart TB
    subgraph Autoloads["Serviços Globais (Autoloads)"]
        RM["RunManager<br/>(Estado da Run, Grafo, Save JSON)"]
        AM["AudioManager<br/>(Pool SFX, Música, Settings JSON)"]
        GF["GameFeel<br/>(Shake, Hitstop, Partículas, Dano)"]
        GM["GameMenus<br/>(Pausa, Opções, Controles, Fim de Demo)"]
    end

    subgraph CenaAtiva["Cena Ativa (Procedural Room / Title Screen)"]
        TS["TitleScreen<br/>(Menu Inicial + Consultório)"]
        PR["ProceduralRoom<br/>(Montagem da Sala, Portas, Inimigos)"]
        HUD["HUD (CanvasLayer)<br/>(Barras, Cápsulas, ZoneMinimap)"]
        PL["Player (Fachada / State Machine)"]
    end

    subgraph ComponentesPlayer["Componentes do Player"]
        ST["PlayerStats"]
        MV["PlayerMovement"]
        CB["PlayerCombat"]
        HL["PlayerHealing"]
        VS["PlayerVisuals"]
    end

    TS --> RM
    TS --> GM
    PR --> RM
    PR --> AM
    PR --> HUD
    PR --> PL

    PL --> ST
    PL --> MV
    PL --> CB
    PL --> HL
    PL --> VS

    CB --> GF
    CB --> AM
    PL --> GF
    PL --> AM
    PL -. "Sinais (hp, breath, special, heal)" .-> HUD
    PL -. "hp_changed == 0" .-> GM

```

### Persistência de Dados (`user://`)

* **`user://pulmon_save.json`**: Gerenciado pelo `RunManager`. Armazena cápsulas acumuladas, níveis dos upgrades comprados no Consultório e estatísticas de *runs*.

* **`user://pulmon_settings.json`**: Gerenciado pelo `AudioManager`. Armazena volumes individuais (`Master`, `Music`, `SFX`) e estado de tela cheia.

## 4. Diagrama de Responsabilidades (SRP — Single Responsibility Principle)

Cada módulo do sistema possui **uma única razão para mudar**, evitando scripts monolíticos e facilitando manutenção e testes:

```
classDiagram
    class Player {
        +State current_state
        +take_damage()
        +use_heal_consumable()
        <<Fachada e Máquina de Estados>>
    }
    class PlayerStats {
        +hp / breath / special
        +apply_damage()
        +consume_breath()
        <<Gestão de Atributos e Debuffs>>
    }
    class PlayerMovement {
        +handle_jump()
        +process_dash_state()
        +apply_knockback()
        <<Física, Locomoção e Knockback>>
    }
    class PlayerCombat {
        +start_light_combo_attack()
        +start_heavy_attack()
        +trigger_special_attack()
        <<Hitboxes, Combos e Cálculo de Dano>>
    }
    class PlayerHealing {
        +check_heal_input()
        +refill_healing_charges()
        <<Gestão de Cargas de Tônico>>
    }
    class PlayerVisuals {
        +update_visuals()
        <<Animações e Espelhamento>>
    }
    class RunManager {
        +dungeon_rooms
        +start_new_run()
        +save / load JSON
        <<Geração Procedural e Meta-Progressão>>
    }
    class AudioManager {
        +play_sfx()
        +play_music()
        +save_settings()
        <<Áudio, Buses e Preferências>>
    }
    class GameFeel {
        +shake_camera()
        +hitstop()
        +spawn_damage_number()
        <<Feedback Tátil e Visual>>
    }
    class ZoneMinimap {
        +_scan_current_room()
        +_draw()
        <<Leitura Espacial e Render Vetorial>>
    }

    Player *-- PlayerStats
    Player *-- PlayerMovement
    Player *-- PlayerCombat
    Player *-- PlayerHealing
    Player *-- PlayerVisuals
    PlayerCombat ..> GameFeel : usa
    PlayerCombat ..> AudioManager : usa
    Player ..> RunManager : consulta
    ZoneMinimap ..> Player : acompanha

```

| Módulo | Responsabilidade Única | 
| ----- | ----- | 
| `player.gd` | Orquestrar a máquina de estados e atuar como fachada (*Facade*) para sistemas externos. | 
| `player_stats.gd` | Controlar HP, fôlego, especial, exaustão, dispneia e sufocamento. | 
| `player_movement.gd` | Processar gravidade, pulo, escalada em parede, *dash* e *knockback*. | 
| `player_combat.gd` | Gerenciar *buffers* de ataque, combos, *hitboxes* e aplicação de dano. | 
| `player_healing.gd` | Controlar cargas, recarga e consumo do tônico curativo. | 
| `player_visuals.gd` | Sincronizar sprites, animações e direção visual do personagem. | 
| `run_manager.gd` | Gerar o grafo procedural da zona, gerenciar inventário da *run* e persistir meta-progressão. | 
| `audio_manager.gd` | Gerenciar *pool* de SFX, reprodução contínua de música, *buses* de áudio e configurações salvas. | 
| `game_feel.gd` | Executar efeitos de impacto (*hitstop*, *camera shake*, partículas e números flutuantes). | 
| `game_menus.gd` | Controlar overlays de Pausa, Controles, Opções, Game Over e Vitória. | 
| `zone_minimap.gd` | Escanear a geometria da sala atual e renderizar o minimapa vetorial *rubber hose* em tempo real. | 

## 5. Stack Utilizada

* **Engine:** Godot Engine 4 (Renderizador OpenGL 3.3 Compatibility)

* **Linguagem:** GDScript (com tipagem estática)

* **Persistência:** JSON local via `FileAccess` (`user://`)

* **Áudio:** `AudioServer` com *buses* dedicados (`Master`, `Music`, `SFX`), *object pooling* para efeitos sonoros e assets em `.wav` / `.ogg`

* **UI & Renderização:** Nós `Control` / `CanvasLayer` com desenho vetorial procedural (`_draw`, `StyleBoxFlat` com *antialiasing*)

* **Versionamento:** Git & GitHub (commits semânticos)

## 6. Log de Engenharia de Prompt

O desenvolvimento do **Pulmon** contou com engenharia de prompt iterativa aplicada à arquitetura, depuração e polimento do jogo. Abaixo está o registro das principais iterações:

| Fase | Objetivo do Prompt | Decisão Técnica / Resultado Obtido | 
| ----- | ----- | ----- | 
| **1. Modularização do Player** | Refatorar um script monolítico de personagem aplicando SRP sem quebrar referências do HUD e inimigos. | Criação do padrão *Facade* em `player.gd` com propriedades *proxy* e divisão em 5 componentes (`Stats`, `Movement`, `Combat`, `Healing`, `Visuals`). | 
| **2. Meta-Progressão & Save** | Implementar economia de cápsulas persistente e tela de Consultório no Menu Inicial. | Persistência em `user://pulmon_save.json` no `RunManager` e modal navegável por teclado e controle em `title_screen.gd`. | 
| **3. Game Feel & Áudio** | Adicionar impacto aos golpes, dano e cura, além de música contínua entre salas e banco de SFX retrô. | Criação dos Autoloads `GameFeel` e `AudioManager` com *pool* de 8 canais SFX, correção de tipagem estática no Godot 4 e geração do pacote de 10 efeitos sonoros `.wav` anos 1930. | 

## 7. Progresso de Desenvolvimento e Roadmap

**Progresso Atual do Projeto: `40%`**

`[████████░░░░░░░░░░░░] 40%`

> A **Versão Demo (Zona 1 — Brônquios)** estabelece a base jogável, arquitetura modular e o loop principal de *roguelite*. Os próximos marcos planejados para a versão completa incluem:

- [x] **Base Jogável e Demo (Zona 1):** Movimentação, combate inicial, geração procedural, chefe da Zona 1, Farmácia/Consultório e persistência em JSON.
- [ ] **Novas Mecânicas de Combate:** Introdução de *parry* (aparar golpes), ataques aéreos/mergulho, novas armas médicas desbloqueáveis e sinergias entre upgrades.
- [ ] **Aumento na Variedade de Inimigos:** Novos arquétipos de patógenos com padrões distintos (voadores, suporte/cura, emboscadores e novos mini-chefes mutantes).
- [ ] **Adição de Novos Biomas (Zonas):** Expansão da jornada anatômica para novas regiões do sistema respiratório (como Traqueia, Alvéolos e Pleura), com mecânicas ambientais e chefes próprios.
- [ ] **Melhorias Gráficas e Polimento Visual:** Iluminação dinâmica 2D, partículas ambientais por bioma, animações adicionais de transição/impacto e refinamento de cenários no estilo *rubber hose*.
| **4. Menu de Opções** | Centralizar controle de volume por *bus* (`Master`, `Music`, `SFX`) e modo Tela Cheia com persistência. | Persistência em `user://pulmon_settings.json` e integração do modal de Opções no `GameMenus` (acessível tanto pelo Menu Inicial quanto pela Pausa). | 
| **5. Minimapa *Rubber Hose*** | Evoluir o minimapa de um grafo de salas para um mapa espacial em tempo real da sala atual, sem serrilhado e com o rosto do personagem. | Substituição de `SubViewport` com MSAA (incompatível com transparência no OpenGL Compatibility) por renderização vetorial via `draw_set_transform` em `zone_minimap.gd`, incluindo miniatura animada do rosto do médico. | 
| **6. Polimento da Demo** | Preparar o projeto para apresentação em sala de aula (limpeza de debug, guia de controles, correção de câmera e build). | Remoção de tags técnicas de `SEED`, adição da aba de Controles na Pausa, *snap* explícito da `Camera2D` ao carregar salas e configuração de exportação portátil (`Embed PCK`). | 

## Licença

Projeto desenvolvido para fins acadêmicos e demonstração de portfólio.
