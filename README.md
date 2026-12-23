# Simply Pool

Billar 3D para jugar contra la CPU, de a dos en una computadora o en solitario.

## Modos

- **Clásico**. Bola 8 sin poderes.
- **Caos**. Bola 8 con una selección de poderes por partida.
- **Contrarreloj**. Elegí 1, 3, 5 o 10 minutos por jugador. El tiempo es acumulado y se detiene durante el movimiento de las bolas y las pausas. Si el reloj llega a cero, gana el rival.
- **Desafíos**. Seis mesas individuales con objetivos y un límite de tiros. Una falta termina el intento. Podés reintentar desde la pausa y consultar tus mejores marcas en la lista de desafíos.

## Controles

| Para… | Hacé esto |
| --- | --- |
| Girar la cámara | Usá las flechas o arrastrá con el clic derecho. |
| Acercar o alejar | Usá la rueda del mouse. |
| Apuntar y golpear | Mantené el clic izquierdo sobre la blanca, llevá el taco hacia atrás y después empujalo hacia adelante sin soltar. Apuntá al centro para un golpe recto o hacia un borde para darle efecto. |
| Regular la fuerza | La marca verde indica un golpe suave, la amarilla uno medio y la roja uno fuerte. Soltá el clic para cancelar el tiro. |
| Colocar la blanca tras una falta | Hacé clic en un lugar libre del paño. |
| Ver la mesa desde arriba | Presioná **V** o usá el botón de cámara de la esquina inferior derecha para alternar la vista cenital. Con la blanca en mano, hacé clic para colocarla. Al preparar un tiro, hacé clic en la mesa para orientar la cámara hacia ese punto y volver al taco. |
| Mostrar la trayectoria | En **Ajustes** activá **Guía de trayectoria**. Está apagada por defecto. Estima el recorrido de la blanca hasta el primer choque según la fuerza y el efecto. |
| Pausar | Presioná **Esc** para consultar la última falta. La lamparita del menú prende o apaga las luces del bar. |
| Jugar con o sin poderes | Elegí Caos o Clásico al iniciar una partida local. |

## Rivales y opciones

En **Juego local** podés elegir dos jugadores locales, un rival concreto, **CPU aleatoria** o **Sortear entre elegidos**. Nico conserva el juego clásico, Lola busca el activador, Inés prefiere tiros seguros, Bruno se arriesga, Valentina calcula cortes y Santi está aprendiendo. En **Caos → Elegir poderes** marcá los que querés para esa partida. La revancha conserva el rival y la selección.

Al disparar, la cámara elige uno de los dos lados largos. La vista se abre con una transición animada en todos los tiros, incluso en el saque.

## Reglas básicas

- En el saque tiene que entrar una bola o llegar al menos cuatro bolas de color a las bandas. Si entra la negra en el saque, gana el rival.
- La primera embocada válida después del saque asigna los grupos. Las **lisas** van del 1 al 7 y las **rayadas**, del 9 al 15. Si embocás una de tu grupo sin cometer falta, seguís jugando.
- Si la blanca entra en una tronera, una bola sale de la mesa, no tocás ninguna o tocás primero una bola que no corresponde, el rival puede colocar la blanca donde haya lugar.
- Para ganar, completá tu grupo y embocá la **negra (8)** en un tiro posterior. Si la embocás antes de tiempo o con falta, o si la negra sale de la mesa, perdés.

El **HUD** muestra de quién es el turno, qué bolas quedan por embocar y cuántos tiros dura el poder activo. En **Cómo jugar** podés consultar los controles, las reglas y los poderes.

## Poderes sorpresa

El activador **?** puede aparecer una vez asignados los grupos y después de que cada jugador complete un tiro con su grupo. Se activa cuando lo toca la blanca o cualquier bola de color. El efecto dura entre **1 y 3 tiros posteriores**.

| Poder | Qué hace |
| --- | --- |
| Bolas pesadas | Hace que las bolas de color pesen más. |
| Rebote extra | Hace que las bolas reboten más contra las bandas. |
| Bolas grandes | Agranda las bolas de color. |
| Pared | Agrega una barrera que rebota las bolas. |
| Bolas invisibles | Oculta las bolas de color y deja sus sombras como pista. |
| Bolas falsas | Permite que algunas bolas atraviesen a otras. |
| Troneras bloqueadas | Tapa hasta cinco troneras temporalmente. Siempre queda una abierta. |
| Ochos malditos | Disfraza de negras las bolas de color y deja una visible por grupo. Si entra esa bola, se revela otra de su grupo si queda alguna.  |

## Prueba de la mesa

Desde la raíz del proyecto, ejecutá `godot --headless --fixed-fps 60 --script res://tests/mesa.gd`. Comprueba las seis bocas, las bandas y los límites del paño con 400 lanzamientos de la blanca.
