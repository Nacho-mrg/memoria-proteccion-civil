<p align="center"><img src="recursos/logo-app.png" width="260" alt="Protección Civil Guadarrama"></p>

# PC Plataforma

Aplicación de Protección Civil Guadarrama para Mac y Windows. Hasta la 1.2.5 se llamaba «Memoria Protección Civil», y hasta la 2.1.0.1, «PC Administración». Crea la memoria anual de la agrupación, en Word y en PDF, a partir de los partes. Le das la carpeta del año y ella lee los partes, hace el recuento y redacta el documento. También hace informes de un mes o de un trimestre, y enseña las horas de cada voluntario y el estado de los vehículos. Desde la 2.1.0.0 tiene un centro de formación, con el material y los test de cada mes.

Los partes se leen y se guardan en tu ordenador. Solo salen de él si el administrador los sube a la nube o activa la copia de seguridad, las dos en Firebase, y siempre se cifran antes de subirlos. La aplicación se conecta a internet para comprobar tu cuenta, para la formación, los partes compartidos y la copia (Firebase, de Google) y para mirar si hay una versión nueva (GitHub).

![Panel con el cuadrante del año](capturas/panel.png)

*Las capturas están hechas con datos ficticios.*

## Descargar

| Sistema | Archivo |
| --- | --- |
| Mac (macOS 13 o posterior) | [Descargar .dmg](https://github.com/Nacho-mrg/memoria-proteccion-civil/releases/latest/download/PC-Plataforma-Mac.dmg) |
| Windows (64 bits) | [Descargar .exe](https://github.com/Nacho-mrg/memoria-proteccion-civil/releases/latest/download/PC-Plataforma-Windows.exe) |

## Instalar

La aplicación no lleva firma de desarrollador de pago, así que el sistema avisa la primera vez que se abre.

**Mac**

1. Abre el `.dmg` y arrastra la aplicación a Aplicaciones.
2. Ábrela. Cuando salga el aviso, ciérralo sin mover la aplicación a la papelera.
3. Ve a Ajustes del Sistema, Privacidad y seguridad, y pulsa «Abrir igualmente».

**Windows**

1. Abre el `.exe`.
2. Si aparece el aviso de Windows, pulsa «Más información» y después «Ejecutar de todas formas».

## Usar

1. Arrastra a la ventana la carpeta con los partes del año, o pulsa «Elegir carpeta…».
2. Repasa el panel. Todavía no se ha creado ningún archivo.
3. Si hay que cambiar una cifra, escríbela en «Corregir datos».
4. Pulsa «Guardar memoria». La memoria en Word y en PDF y un Excel de control se guardan al lado de la carpeta. Si ya había una memoria, no la sustituye: crea otra con un número.
5. Mira la pestaña «Avisos», que recoge lo que no se ha podido leer con seguridad. Si después corriges algo, pulsa «Volver a guardar».

En pantalla completa todo crece en proporción. En Windows se pone y se quita con F11.

![Pantalla de inicio](capturas/inicio.png)

### Informe de un periodo

Con «Informe de un periodo…» se hace la misma memoria solo de un mes, un trimestre o un semestre. Se guarda en Word, en PDF y con su Excel de control. Si el histórico tiene esos mismos meses del año anterior, también los compara.

### Avisos

Aquí sale lo que conviene comprobar: horas imposibles, posibles duplicados, fechas dudosas, partes que no cuadran con el histórico o que no se han podido leer. Puedes filtrar por tipo y por sanitario o general, abrir el parte y marcar cada aviso como revisado. Marcarlo no cambia ninguna cifra: solo pasa a «Revisados», desde donde se puede devolver a sin revisar. En el Excel de control siguen estando todos, en la hoja «A revisar», con los revisados señalados.

![Pestaña de avisos](capturas/avisos.png)

### Voluntarios

Guardias, preventivos, horas y último servicio de cada persona. Si escribes un mínimo de horas al año, se señala a quien no llega. «Guardar Excel de voluntarios…» crea un archivo aparte, con las horas mes a mes.

El histórico dice cuántos fueron a cada servicio, pero no quiénes. Por eso las horas salen en dos columnas:

- **En partes:** servicios en los que un parte de actividad, un asistencial o una revisión de vehículo dice que esa persona estuvo.
- **Estimadas:** las asistencias del histórico sin nombre, repartidas entre los demás voluntarios según las veces que consta cada uno. Hace falta que al menos una de cada cinco asistencias tenga nombre.

El total es aproximado. Cuantos más partes haya en la carpeta, más se acerca. Para un reconocimiento o un mínimo de horas, compruébalo antes con el registro de la agrupación.

La guardia de mañana cuenta de 9:00 a 15:00 y la de tarde de 15:00 a 21:00. Un día completo son dos guardias. Son datos personales y no aparecen en la memoria.

![Pestaña de voluntarios](capturas/voluntarios.png)

### Vehículos

Revisiones de cada vehículo mes a mes, fecha de la última e incidencias, con el parte de cada una.

![Pestaña de vehículos](capturas/vehiculos.png)

### Carpetas guardadas

Al meter una carpeta, la aplicación guarda dentro una copia de los partes. La próxima vez puedes abrirla desde la pantalla de inicio, sin volver a buscarla ni esperar a que se lea.

Es una copia: si añades partes a la carpeta original, vuelve a meterla y la copia se actualizará. Con «Quitar» se borra la copia, no la carpeta original.

### Histórico en Excel

Si la agrupación apunta sus servicios en su propia aplicación, exporta el histórico a Excel y añádelo con «Añadir histórico en Excel…», o arrástralo a la ventana. Se guarda dentro y completa la memoria de cualquier año que abarque.

Lo que esté a la vez en el histórico y en los partes se cuenta una sola vez:

- **Servicios y horas:** manda el histórico. Un parte que coincide en día y hora no suma otro servicio. Si un parte no está en el histórico, se añade.
- **Intervenciones e incidencias:** se toman de los partes, que traen el detalle, y del histórico solo se añaden las que falten.
- **Voluntarios:** el histórico dice cuántos fueron, no quiénes. Por eso la memoria habla de «al menos» tantos voluntarios activos cuando faltan partes.

Con «Memoria sin partes» se hace la de un año solo con el histórico. Los totales del año anterior también salen de él, salvo que los escribas a mano.

Cuando tengas un Excel más reciente, pulsa «Actualizar…». Sustituye lo guardado en las fechas que abarca y conserva el resto. El Excel tiene que llevar, al menos, las columnas `fecha`, `tipo`, `hora_inicio`, `hora_fin` y `total_asistentes`.

Puede haber servicios en el histórico sin ningún asistente apuntado. Suman como servicio, con 0 horas. En «Corregir datos» puedes elegir que no cuenten; entonces tampoco cuentan los del año anterior al comparar.

Las cifras escritas en «Corregir datos» mandan sobre todo lo demás.

### Menú e inicio

El menú está siempre a la izquierda, menos en la vista de la memoria: Inicio, Formación, Inventario, Pedidos y Personas, según los permisos de cada uno. Si hay una memoria abierta, también se vuelve a ella desde ahí.

Inicio enseña lo que hay pendiente (material caducado, a punto de caducar o por reponer, y test sin hacer) y, al lado, la memoria anual con las carpetas guardadas y el histórico. Al pulsar algo pendiente se abre directamente.

### Centro de formación

Se abre con «Formación», en el menú. Arriba se eligen la asignatura, el mes y el año; a la izquierda salen los temas y a la derecha el material y el test del que se elija.

- **Quien tiene acceso a la formación** lee y descarga el material y hace los test. Cada test se hace una sola vez; al enviarlo se ve la nota y qué respuestas eran las correctas.
- **Quien puede subir cursos** añade con «Asignaturas y años…» otras asignaturas, además de Sanitaria y Emergencias, y los años siguientes a 2027. Una asignatura o un año con temas no se puede quitar, y los años anteriores a 2027 solo salen si ya tienen temas. También crea los temas, añade archivos y prepara el test: preguntas con entre 2 y 6 respuestas y una correcta. Se admiten PDF, Word, PowerPoint, Excel, OpenDocument, texto e imágenes de hasta 60 MB cada uno. También puede borrar un test ya hecho, con sus notas, y crearlo de nuevo. Con «Ocultar test» nadie puede hacerlo hasta que se pulse «Mostrar test»; quien ya lo hizo sigue viendo su nota.
- **Quien puede ver notas** tiene en cada test el botón «Ver resultados de los alumnos», con la nota y las respuestas de cada persona. «Resultados de todo» seguido del año añade la media de cada una. Los dos se exportan en PDF.
- **El administrador** puede hacer todo lo anterior. Cuando alguien ya ha hecho un test, las preguntas no se pueden cambiar: hay que borrar el test y crearlo otra vez. El administrador también puede borrar solo las respuestas, para que se repita el mismo.

Los apuntes en Word (`.docx`) se leen en el propio tema, sin abrir el archivo: títulos, listas, tablas, imágenes, enlaces y notas al pie. «Ocultar» los pliega. Los gráficos, los dibujos y las imágenes en formatos propios de Word no se ven ahí; un aviso indica dónde están, y salen al descargar el documento. Los `.doc` antiguos hay que guardarlos antes como `.docx`.

### Permisos

Las cuentas creadas desde la aplicación empiezan al menos con «Formación». Las creadas en la consola de Firebase no pueden usar nada hasta que se les da acceso. En «Personas» sale cada persona con cuenta, haya entrado ya o no, y en su ficha están sus permisos: partes y memoria, formación, subir cursos, ver notas, crear usuarios, ver inventarios, editar inventarios, pedidos y dar permisos. «Quitar todos los permisos» la deja sin acceso.

«Todos los permisos» los da todos de golpe, menos «Dar permisos». Quien puede dar permisos tiene también todos los demás, incluidos los partes compartidos. En los dos casos entran los permisos que se añadan en próximas versiones.

Quien puede dar permisos cambia los de los demás, menos «Dar permisos», que solo lo da el administrador. No puede cambiar los suyos, ni los del administrador, ni los de otra persona que también dé permisos, y no ve la copia de los partes. También desbloquea a quien ha gastado los intentos del PIN, menos al administrador.

El administrador ve los correos de todos. También los ve quien puede dar permisos o ver notas, y las reglas dejan leer esa lista a quien sube cursos, porque hace falta para borrar las notas de un test.

Los permisos de formación los comprueba Firebase. También el de los partes compartidos: al quitarlo, lo que esa persona hubiera descargado se borra de su ordenador la próxima vez que la aplicación se conecta. Las carpetas que haya metido ella no se tocan. «Recargar», abajo, vuelve a mirar los permisos sin cerrar la aplicación.

### Usuarios nuevos

Quien tiene el permiso «Crear usuarios», y el administrador, da de alta a los que llegan. En «Personas», con «Crear usuario…», escribe el correo y la aplicación crea la cuenta con la contraseña inicial, que es la misma para todas y sale en pantalla. La persona tiene que poner la suya la primera vez que entra. Hasta entonces, cualquiera que sepa su correo podría entrar con la inicial: conviene que lo haga cuanto antes. Antes de crearla, el administrador y quien puede dar permisos eligen los que tendrá; «Formación» va siempre puesta. Quien solo tiene «Crear usuarios» no los elige: la cuenta empieza con «Formación». Tampoco ve la lista de personas ni puede dar accesos.

Si ya había una cuenta con ese correo, solo el administrador puede autorizarla. Una cuenta creada por otro camino no puede guardar nada ni sale en la lista hasta que se autoriza.

### Cuentas borradas

Las cuentas se borran en Firebase (Authentication). Después, cuando el administrador pulsa «Recargar», la aplicación comprueba qué cuentas siguen existiendo y quita de la lista las que ya no están, con sus permisos y su PIN. Las notas de los test se conservan.

### Inventarios

Hay tres: sanitario, de logística y de bomberos. Se cambia de uno a otro arriba a la izquierda, y cada uno tiene su Excel.

En «Inventario» se elige el Excel. Vale en .xlsx, .xlsm, .xltx, .xls y .csv; los .xlsb y .ods hay que guardarlos antes como .xlsx. A la izquierda sale la lista por grupos, con buscador y con filtros para lo caducado, lo que caduca en tres meses y lo que urge reponer, y a la derecha la ficha del material elegido o un resumen de todo. Lo mejor es que tenga una fila de títulos con «Material» y, al lado, «Unidad», «Caducidad» o «Urge». Si los títulos son otros, la aplicación busca la columna del nombre y enseña las demás tal como vienen. Puede tener varias tablas en la misma hoja, cada una con su título encima.

El archivo se queda cifrado en el ordenador. Solo el administrador puede subirlo a la nube, y entonces lo ve quien tenga el permiso «Ver inventarios» o «Editar inventarios». En la nube no va cifrado con clave propia: lo protegen las reglas de Firebase.

Quien tiene «Editar inventarios», y el administrador, corrige en la ficha el nombre, las unidades, la caducidad y los demás datos de un material de la nube. El grupo no se cambia, y los nombres cambiados solo se ven desde la 2.7.0. No puede subir, cambiar ni quitar el Excel: lo impiden las reglas. También puede añadir materiales con «Añadir material…» y quitar los añadidos así. Todo eso se guarda aparte: el Excel de la nube no cambia, y al subir otro se pierde.

«Descargar Excel…» guarda una copia con las correcciones y los materiales añadidos ya puestos. Conserva el formato del original, menos en los .xls y .csv, o cuando en la hoja no hay sitio para una columna que falta: entonces sale una tabla sencilla en .xlsx.

### Pedidos

Es la lista de lo que la agrupación quiere comprar. Quien tiene el permiso «Pedidos», y el administrador, añade, cambia y borra los pedidos de cualquiera, y los marca como pendientes, aprobados, comprados o rechazados. Los demás no los ven.

Cada pedido es sanitario, de emergencias o de vehículos, y lleva un producto o varios, con su cantidad y su precio por unidad. La aplicación calcula el importe de cada uno y el total. El precio es opcional, y el IVA no se calcula. Los pedidos hechos con la 2.2.0 salen como «Sin tipo» hasta que se editan.

Cada pedido se guarda en PDF de dos formas: «Con precios, para el ayuntamiento…», con los importes, el total y las notas, y «Sin precios, para las empresas…», solo con los productos y las cantidades. Ninguno de los dos es una factura: la factura la hace quien vende.

### Partes e histórico en la nube

El administrador sube desde «Personas», en «Partes e histórico», la carpeta de un año, que antes tiene que haber metido en la aplicación, y el Excel del histórico. Quien tiene «Partes y memoria» los encuentra en la pantalla de inicio:

- La carpeta se descarga la primera vez que se abre y queda cifrada en ese ordenador. Después solo se bajan los cambios. Sin conexión se abre lo último descargado.
- El histórico se añade solo.
- Se suben los PDF y la portada; otros archivos de la carpeta, como los Word, no.

En «Ver y cambiar…» el administrador abre, renombra y quita partes, y añade otros en la carpeta que elija. También puede cambiar el año entero por la carpeta de su ordenador, cambiar el Excel o borrarlo todo de la nube.

Los archivos van cifrados con una clave que guarda Firebase y que las reglas solo entregan a quien tiene el permiso. Eso significa que quien controla el proyecto de Firebase, y Google, podrían llegar a abrirlos. Hace falta el visto bueno de la agrupación o del ayuntamiento antes de subirlos.

### Copia de seguridad de cada ordenador

Es aparte de lo compartido y viene desactivada. Si el administrador la activa, cada ordenador con permiso de partes sube sus carpetas guardadas y su Excel del histórico. Se cifran antes de salir y solo se abren con la clave del administrador: ni Google ni los demás usuarios pueden leerlos.

- La clave se enseña al activarla y se puede volver a ver en ese ordenador. Hay que apuntarla: sin ella, la copia no se puede abrir desde otro equipo ni recuperar.
- En «Personas», en «Copia de seguridad», se descargan y se borran las copias. Quitar una carpeta de un ordenador no borra su copia.
- Los históricos añadidos antes de la 2.1.0.0 hay que volver a añadirlos para que se suban.
- El plan gratuito de Firebase guarda 1 GB entre la formación, los partes compartidos y la copia, y deja descargar unos 10 GB al mes. La aplicación enseña lo ocupado y deja de subir antes de llegar al límite. Al llegar a 600 MB avisa al administrador.
- En «Elegir qué borrar» el administrador marca los archivos de formación y las copias que quiere quitar de Firebase. Los test, las notas y lo que haya en cada ordenador se conservan.

Los partes llevan datos personales y de salud. Antes de activar la copia hace falta el visto bueno de la agrupación o del ayuntamiento.

### Cuenta, PIN y archivos protegidos

Desde la 2.0.0.0 hace falta una cuenta para entrar. Las crea quien administra la agrupación; en la aplicación no se pueden crear.

1. Escribe el correo y la contraseña que te han dado. La primera vez se pide cambiarla por una propia.
2. Si el ordenador tenía datos de una versión anterior, pasan a la primera cuenta que entre. Si tenían contraseña, se pide esa vez.
3. Crea un PIN de 6 cifras. A partir de ahí se entra solo con el PIN, y es el mismo en todos tus equipos.

La aplicación se bloquea sola tras 10 minutos sin usarla. En «Ajustes» puedes cambiar ese tiempo, la contraseña y el PIN, o cerrar la sesión.

- **Has olvidado la contraseña:** pulsa «He olvidado la contraseña» y te llegará un correo para poner otra. Al entrar con ella, la aplicación pide el PIN de ese equipo para abrir lo guardado.
- **Has olvidado el PIN:** entra con el correo y la contraseña y crea otro. No se pierde nada.
- **Has gastado los 5 intentos del PIN:** la aplicación se bloquea y en «Personas» sales como «Bloqueada». El administrador, o quien puede dar permisos, pulsa «Desbloquear…» en tu ficha. Durante un día puedes entrar en ese equipo con el PIN 123456 y la aplicación te hace poner uno nuevo. También puedes entrar con tu contraseña. Para que se pueda desbloquear, ese equipo tiene que haber abierto antes la versión 2.6.0 o posterior con internet.
- **Has olvidado las dos cosas:** lo guardado en ese equipo no se puede recuperar. Hay que volver a meter las carpetas y el histórico.
- **Sin internet:** se puede entrar con el PIN hasta 7 días después de la última comprobación. Si se desactiva una cuenta, deja de abrir en cuanto el equipo se conecta.

Cada cuenta tiene lo suyo aparte, aunque compartan ordenador. Los partes, el histórico y las cifras corregidas a mano se guardan cifrados. Si alguien cambia, intercambia o borra desde fuera uno de esos archivos, la aplicación lo avisa y no lo usa.

Lo que no protege:

- **Un PIN tiene solo un millón de combinaciones.** Frena a quien se siente delante del ordenador, pero no a alguien con conocimientos que se lleve copiados los archivos.
- **Los archivos de fuera**: tus carpetas originales, tu Excel y los Word, PDF y Excel que genera la aplicación siguen siendo archivos normales.
- **El borrado y las copias antiguas**: quien use tu cuenta del ordenador puede borrar lo guardado o reponer una copia anterior completa. Guarda siempre los originales.

### Qué partes lee

- Partes de actividad de voluntarios.
- Partes asistenciales.
- Revisiones de vehículos.

También lee partes escaneados, reconociendo el texto de la imagen.

### Cómo tiene que estar la carpeta

Los partes pueden estar repartidos en carpetas por meses o todos sueltos en una sola. Si están sueltos, el nombre del archivo ayuda a situarlos:

| Parte | Nombre | Significado |
| --- | --- | --- |
| Actividad y vehículos | `20260314` | Año, mes y día |
| Asistencial | `20260305` | Año, mes y número de parte dentro del mes |

El día de un asistencial se toma de la fecha escrita dentro del parte. Usa una carpeta distinta para cada año.

### Guardias sin parte

El panel señala las guardias de las que hay un parte asistencial o una revisión de vehículo, pero no el parte de actividad de voluntarios. Si de una guardia no hay ningún papel en la carpeta, la aplicación no puede saber que existió, salvo que conste en el histórico.

## Actualizar

Al abrirse, la aplicación mira si hay una versión nueva. Si la hay, enseña los cambios y puedes elegir entre «Instalar ahora» y «Recordármelo más tarde», que vuelve a avisar la próxima vez que la abras. También puedes mirarlo cuando quieras con «Buscar actualizaciones».

Al instalarla, la aplicación se cierra y se vuelve a abrir sola. El aviso automático funciona desde la 1.2.3; antes hay que pulsar el botón. Hace falta la 1.2.0 o posterior; desde una anterior hay que instalarla a mano una vez.

En Mac, las versiones 1.2.0 y 1.2.1 pueden quedarse en «Instalando» al actualizar. La versión nueva ya está instalada: pulsa Opción + Comando + Esc, fuerza la salida de la aplicación y se abrirá sola. Está corregido desde la 1.2.2.

Cada versión va firmada y la aplicación rechaza cualquier descarga que no coincida con esa firma. Los cambios de cada una están en «Notas de parche» y en [Releases](https://github.com/Nacho-mrg/memoria-proteccion-civil/releases).

## Desinstalar

En «Ajustes», pulsa «Desinstalar la aplicación…». Se borran la aplicación, las copias de las carpetas, el histórico, las cifras corregidas a mano, los avisos revisados y los archivos temporales. Tus carpetas originales, los Word, PDF y Excel que hayas guardado y el instalador descargado se quedan como están.

## Código

| Archivo | Contenido |
| --- | --- |
| `Lector.swift` | Lectura de los partes y recuento (Mac) |
| `Memoria.swift` | Creación del Word y del Excel (Mac) |
| `Informes.swift` | Avisos, voluntarios, vehículos, periodos y PDF (Mac) |
| `Pestanas.swift` | Pestañas de avisos, voluntarios y vehículos (Mac) |
| `App.swift` | Ventana de la aplicación (Mac) |
| `Almacen.swift` | Carpetas guardadas, ajustes y desinstalación (Mac) |
| `Historico.swift` | Lectura del histórico en Excel y cruce con los partes (Mac) |
| `Cuenta.swift` | Inicio de sesión y PIN (Mac) |
| `Caja.swift` | Cifrado de lo guardado y pantallas de entrada (Mac) |
| `Nube.swift` | Permisos, formación y copia cifrada en Firebase (Mac) |
| `Comun.swift` | Partes e histórico compartidos y usuarios nuevos (Mac) |
| `Formacion.swift` | Pantallas de formación y administración (Mac) |
| `Apuntes.swift` | Lectura de los apuntes en Word (Mac) |
| `Actualizador.swift` | Actualizaciones y notas de parche (Mac) |
| `windows/` | La misma aplicación para Windows, hecha con Electron |
| `windows/icono.py` | Crea el icono de Windows a partir del logotipo |
| `recursos/` | Imágenes, notas de parche, dirección de las actualizaciones y datos públicos del proyecto de Firebase |
| `Pedidos.swift` | Pantalla de pedidos (Mac) |
| `recursos/excel.js` | Escribe los cambios en el Excel del inventario (Mac y Windows) |
| `recursos/tablas.js` | Lee los .xls y .csv de los inventarios (Mac y Windows) |
| `recursos/reglas-firebase.json` | Reglas que hay que poner en Realtime Database |
| `compilar.sh` | Compila la aplicación de Mac |
| `publicar.sh` | Crea los instaladores, los firma y publica una versión |

Las reglas de lectura están escritas dos veces, en `Lector.swift` y en `windows/lector.js`. Las del histórico, en `Historico.swift` y en `windows/historico.js`. Las de avisos, voluntarios, vehículos y periodos, en `Informes.swift` y en `windows/informes.js`. Las del cifrado, en `Caja.swift` y en `windows/caja.js`. Las de la cuenta, en `Cuenta.swift` y en `windows/cuenta.js`. Las de Firebase, en `Nube.swift` y en `windows/nube.js`. Las de lo compartido, en `Comun.swift` y en `windows/comun.js`. Las de los apuntes en Word, en `Apuntes.swift` y en `windows/apuntes.js`. Si cambias una, cambia la otra para que las dos versiones den las mismas cifras.

### Compilar

En un Mac con las herramientas de Xcode:

```bash
./compilar.sh
```

La aplicación aparece en la carpeta superior. Para probar la de Windows hace falta Node.js:

```bash
mkdir -p windows/app
cp windows/*.js windows/*.html windows/*.css windows/*.ico windows/app/
cp -R recursos windows/app/
cd windows
npm install
npx electron .
```

### Cuentas

Los usuarios se crean desde la aplicación y se desactivan en la consola de Firebase, en Authentication. Para poder crearlos hay que marcar «Habilitar la creación» en Authentication, Configuración, Acciones del usuario, después de poner las reglas: son ellas las que dejan sin acceso a las cuentas creadas por fuera. En Realtime Database se pegan las reglas de `recursos/reglas-firebase.json`, cambiando antes todas las veces que pone `CORREO-DEL-ADMINISTRADOR` por el correo de la cuenta que administra, en minúsculas. Las reglas deciden a qué llega cada usuario; hay que ponerlas antes de instalar una versión que las cambie. La clave de `recursos/cuentas.json` identifica el proyecto y no es secreta.

### Publicar una versión

```bash
./publicar.sh 2.0.1 "Primer cambio" "Segundo cambio"
```

Hacen falta permiso en este repositorio y la clave privada de publicación, que no está aquí.

## Privacidad

Los partes contienen datos personales y de salud, y la aplicación guarda una copia cifrada en la cuenta de usuario del ordenador. A Firebase llegan el correo, la contraseña, la sesión, una huella del PIN, media llave de cada equipo para poder desbloquearlo, los permisos, el material de formación y las respuestas de los test. Los partes y el histórico solo llegan si el administrador los comparte o activa la copia, y van cifrados. Las memorias no se suben nunca. Si vas a dejar de usarlo, quita las carpetas guardadas o desinstala la aplicación desde «Ajustes».

No subas a este repositorio partes, memorias, históricos ni archivos Excel, tampoco como ejemplo en una incidencia.

## Versión anterior (1.2.0)

Para probar las actualizaciones: instala esta versión y pulsa «Buscar actualizaciones». Para el uso normal, descarga la última versión desde el principio de esta página.

- **Windows (64 bits):** [descargar la 1.2.0 (.exe)](https://github.com/Nacho-mrg/memoria-proteccion-civil/releases/download/v1.2.0/Memoria-Proteccion-Civil-Windows.exe)
- **Mac (macOS 13 o posterior):** [descargar la 1.2.0 (.dmg)](https://github.com/Nacho-mrg/memoria-proteccion-civil/releases/download/v1.2.0/Memoria-Proteccion-Civil-Mac.dmg)
