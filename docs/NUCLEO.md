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
