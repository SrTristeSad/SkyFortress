# Auditoria inicial

Base: https://github.com/sterium-ai/deepholm/commit/5fec9a79b9291b1914ba476cc143611d42c30641

MIT, copyright 2026 Sterium AI; preservar LICENSE original. O pacote Pixel Crawler privado nao deve ser redistribuido.

119 scripts de core e 149 arquivos test_*.gd identificados. WorldState expoe apply, preview, tick, get_view_snapshot. A fila de tarefas, reservas, transporte, necessidades e persistencia podem ser preservadas. A navegacao usa Vector3i com z positivo para profundidade subterranea; nao representa torres acima da superficie. A sustentacao, colapso, topologia aerea e renderizacao 3D precisam ser implementados. Manter viewer 2D e testes originais como regressao. Auditoria parcial, sem execucao de Godot.

A dependencia fica em engine/ (clone fixado), isolada do repositorio principal. Esta escolha evita copiar arquivos binarios por uma API textual. O adaptador 3D ainda precisa ser publicado e testado.
