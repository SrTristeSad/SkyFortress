# Núcleo SkyFortress — primeira etapa estrutural

Prioridade: somente simulação. Nenhum arquivo de cena, câmera, interface ou arte foi alterado nesta etapa.

## Contrato experimental

- structural_grid.gd: grade volumétrica acima do solo, coordenadas x/y no plano e z como altura. Fundação explícita, ocupação, prévia não mutante, construção, remoção e colapso determinístico.
- Paredes e escadas requerem sustentação vertical; pisos podem avançar até duas células lateralmente por camada. É uma regra provisória de protótipo, não física de cargas.
- route_service.gd e route_request.gd reutilizam RouteSearch e VerticalLinks do Deepholm sem alterar o código original. A busca continua limitada pelo orçamento original. O índice de ligações é reconstruído uma vez por revisão solicitada. Rotas pendentes e concluídas são invalidadas após mudança da topologia.
- Escadas nesta etapa representam uma conexão vertical de uma célula, não rampas diagonais.
- test_skyfortress_structure.gd cobre sustentação, limites de balanço, colapso, fundação, navegação e invalidação; testar.bat já descobre o teste novo automaticamente.

## Fronteira de integração

O módulo é isolado de WorldState intencionalmente: ainda não é ligado ao agendador, reservas, transporte, inventário, salvamento ou comandos originais. Não há duas simulações de trabalhadores. A próxima etapa do núcleo é inserir o contrato de construção em ConstructionSystem e adaptar a passabilidade e o agendador preservando as regras de tarefas originais. Antes de ligar ao mundo, definir mapeamento de altura e profundidade, estado serializado e migração, sincronização de reservas e remoção segura quando houver atores no bloco. O colapso por enquanto retorna eventos de dados; não aplica dano nem queda a atores.

A grade é limitada a 256x256x64 e até 1.048.576 células. A sustentação recalcula a estrutura inteira; otimização incremental será avaliada com benchmarks. Testes escritos, ainda não executados por ausência do executável Godot no ambiente. Não considerar integração jogável.

## Etapa 2 — ciclo de projetos e checkpoint

- construction_orders.gd usa ConstructionSiteTable e ReservationTable originais para projetos, progresso, ocupação, limite de construtores, interrupção, retomada, cancelamento e devolução de materiais. Os custos e tempos são provisórios (parede: 2 pedras/20 ticks; piso: 1 madeira/10 ticks; escada: 2 madeiras/20 ticks). Só permite planejar blocos com apoio já construído.
- As reservas de célula e de construtor têm namespace sky. O material físico continua sendo responsabilidade do chamador: retirar da origem, transportar e depositar somente o que possui. O adaptador não reserva pilhas nem cria inventário paralelo. Reembolsos devem ser colocados no mundo pelo chamador uma única vez. O progresso é uma chamada por tick pelo agendador futuro, não um relógio independente.
- structure_codec.gd valida e restaura um checkpoint nativo Variant da grade. Não salva no disco, não serializa projetos/atores e ainda não integra o formato de save original. A revisão de topologia é local à instância restaurada.
- test_skyfortress_construction_orders.gd verifica reserva concorrente, materiais, interrupção, conclusão, cancelamento, suporte perdido e restauração. Testes ainda não executados: Godot indisponível.

Próximo: adaptar as reservas físicas, a entrega e o agendador original à nova topologia, inclusive validar que o construtor não fica isolado e tratar a queda de atores. O módulo não é ligado ao jogo ainda. Nenhuma mudança visual.

## Etapa 3 — integração de contratos de materiais e tarefas

- material_transfer.gd utiliza ItemTable, ActorInventory e ReservationTable originais. O transporte físico tem validação de reserva item:<id>, quantidade, capacidade, posição e entrega. A reserva pertence ao job existente; o executor que chama deve finalizar/liberar o job. Cancelamento com devolução cria itens físicos somente em uma célula caminhável.
- construction_planner.gd reutiliza ConstructionGiver original, incluindo escolha de fontes em estoque, exclusão de reservas, controle de vagas e geração de site_fetch/site_work. Não implementa outro agendador.
- test_skyfortress_material_transfer.gd exercita o planejador original com callbacks de fila controlados e ItemTable real, conservação de materiais, reserva concorrente e devolução.
- Limite: o adaptador opera sobre coordenadas de altura da grade experimental; ainda não foi conectado ao TickPipeline/GlobalAssignment/ToilExecutor de WorldState. Os callbacks de submissão nos testes são substitutos controlados, não a fila real. O chamador precisa fornecer ator vivo, confirmar atribuição do trabalho, manter domínio de coordenadas único e tratar reservas e reconciliação após colapso. Não há movimento autônomo implementado nesta etapa. Não passar a ItemTable subterrânea diretamente sem conversão de coordenadas.
- Nenhuma mudança visual; testes escritos e ainda não executados no Godot.

## Etapa 4 — execução headless com agendador real

worker_simulation.gd conecta GlobalAssignment, JobQueue, ConstructionGiver e ItemTable originais à grade estrutural e aos adaptadores. O host possui um relógio explícito, encaminha a geração e seleção de tarefas ao Deepholm e executa as pernas de deslocamento/entrega/trabalho na topologia de altura. Não introduz outra fila ou heurística de atribuição. O teste de integração usa a fila real e tenta completar parede, escada e parede superior.

Limites experimentais: host separado de WorldState e do TickPipeline principal; apenas construção e transporte. Não usa ainda ToilExecutor, necessidades, combate, salvamento de atores ou colisão entre trabalhadores durante movimento. A primeira posição adjacente para site_work é provisória (pode bloquear um projeto que teria outra posição acessível); a entrega tenta posições alternativas. Deslocamento usa quatro ticks por célula. A mudança de topologia descarta buscas pendentes e pernas ativas. Atores sem apoio não caem ainda; mantêm inventário até existir local seguro. Projetos sem apoio e sem posição de reembolso segura precisam de tratamento adicional. Não ligar ao jogo ainda.

Teste escrito, não executado no Godot neste ambiente. Nenhuma alteração de cena, interface ou arte.

## Etapa 5 — segurança de trabalhadores e conectividade

- Reutiliza RegionMap do Deepholm, com cache por revisão e alcance estrito entre células caminháveis. Seleção de posição de trabalho considera regiões acessíveis e alterna posições após novas submissões.
- Antes do último tick de uma obra, uma cópia hipotética da grade verifica se o bloco cortaria o acesso de algum trabalhador a todos os estoques anteriormente acessíveis. Protege também células de estoque. Sem estoque acessível não há garantia de rota de fuga. Não modifica a grade durante a análise.
- A execução impede dois atores de ocupar a mesma célula durante deslocamento. Após 16 ticks bloqueados, libera a tarefa e devolve o material carregado ao chão quando seguro. Não resolve todos os impasses nem faz desvio dinâmico de outros atores.
- Gravidade resolve queda vertical após perda de apoio, com evento e dano provisório de 10 HP por célula além da primeira. Sem pouso válido o ator vira registro terminal, mantendo inventário como registro de perda; sem simular recuperação no vazio. Pouso ocupado aguarda uma célula livre. HP inicial provisório de 100.
- Teste de regressão cobre isolamento, cache de regiões, queda e vazio. A suíte não foi executada: Godot e acesso direto à rede indisponíveis no container. O host ainda não está integrado ao WorldState principal. Nenhum arquivo visual alterado.

## Etapa 6 — necessidades individuais

Reutiliza ActorNeeds e NeedGiver originais: fome, sede, descanso, decaimento por acumulador inteiro, limiares de urgência/crítico, seleção por distância e qualidade, reservas, atribuição exclusiva e espera progressiva quando falta fonte. O ciclo headless consome uma unidade real de alimento da ItemTable, com saciedade do conteúdo original, permite beber em ponto registrado e descansar por 60 ticks em ponto de repouso registrado. Água e repouso são registros de células, ainda não objetos construíveis. Usa o dia de 2200 ticks do conteúdo original. A interrupção de construção é encerramento e reemissão da tarefa pelo ConstructionGiver, preservando progresso e devolvendo carga; não é retomada do mesmo job. Mudança topológica refaz buscas de necessidade, mantendo compromissos já criados e reiniciando backoff. Sem efeitos adicionais de fome extrema, humor, quartos, agricultura ou camas reais. Não altera o WorldState principal.

Teste headless cobre alimentação física, água, descanso, reservas e necessidade sem fonte. Ainda não executado no Godot. Nenhuma mudança visual.

## Etapa 7 — recursos naturais e coleta

NaturalResources registra depósitos determinísticos de árvore, pedra e arbusto, com designação explícita de uma coleta por vez, trabalho em ticks, esgotamento e regeneração de fontes renováveis. A coleta usa GlobalAssignment/JobQueue existentes, inventário do ator e ItemTable: um trabalhador coleta até a capacidade, caminha até estoque acessível e descarrega. Sem estoque acessível não inicia trabalho. Interrupção após coleta pode deixar material no chão; não há ainda tarefa genérica de recolhimento de carga abandonada. Recursos são células caminháveis provisórias, sem bloqueio de passagem ou árvores físicas. Árvores: 4 madeira, 12 ticks, regeneração 600; rochas: 6 pedra, 16 ticks, finitas; arbustos: 3 alimento, 8 ticks, regeneração 300. Valores de balanceamento provisórios. Protege depósitos ativos de novas construções. Teste de regressão cobre coleta, estoque, capacidade, esgotamento e regeneração. tools/test_core.sh prepara a revisão fixa e executa os testes específicos, exigindo PASS e ausência de erros de script. Não executado localmente. Não altera a interface ou o WorldState original.
