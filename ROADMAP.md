# Grand Castilla - Roadmap

Juego sandbox urbano en tercera persona ambientado en Castilla, desarrollado en Godot 4 (Forward+ / Jolt Physics) y Blender.

## Vision general

- Estilo visual: semi-realista (referencia GTA V / VI) con materiales PBR, iluminacion fisica y texturas basadas en referencias reales del barrio.
- Alcance inicial: bloque jugable de 4 a 6 cuadras clave de Castilla, construido de forma modular para poder expandir el mapa sin rehacer la base.
- Prioridad de desarrollo: mecanicas de conduccion, combate, crimen y persecuciones primero; historia y misiones despues.

## Fases

### Fase 1 - Prototipo jugable (escena de pruebas)
- Personaje en tercera persona: caminar, correr, saltar y camara orbital con colision de paredes y modo de apuntado.
- Vehiculos: fisica basica de carro y moto, entrar, salir y robar vehiculos.
- Combate inicial: apuntado, disparo, recarga y sistema de vida/daño.
- HUD basico (salud, municion, velocidad).

### Fase 2 - Vertical slice de Castilla (4 a 6 cuadras)
- Trazo a escala real usando referencias del barrio.
- Kit modular en Blender: calles, andenes, postes, mobiliario urbano y fachadas reutilizables.
- Ciclo dia/noche con alumbrado publico e iluminacion ambiental.

### Fase 3 - Calles vivas, crimen y policia
- Peatones con navegacion por andenes y reacciones basicas al jugador.
- Trafico vehicular por carriles (vehiculos utilizables por el jugador).
- Sistema de busqueda por estrellas: respuesta policial a pie y en patrulla segun los crimenes cometidos.
- Audio urbano, motores, disparos y radio de vehiculos.

### Fase 4 - Expansion e historia
- Ampliacion del mapa con mas cuadras del barrio.
- Mas armas y tipos de vehiculos.
- Misiones principales y secundarias.
- Menu principal, guardado de partida y exportacion final para Windows.

## Convenciones del repositorio

- Codigo limpio sin comentarios redundantes; comentar solo decisiones tecnicas no evidentes.
- Documentacion directa y concisa en texto plano, sin adornos innecesarios.
