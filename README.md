# Checklist operativo

## Configuración de Supabase

La interfaz está en `index.html`. Las reglas y funciones de administración se
instalan desde las migraciones SQL; la interfaz actual ya no depende de la Edge
Function `admin-users`.

1. Ejecuta las migraciones en orden en el SQL Editor del proyecto:
   - `supabase/migrations/20261201000000_operations_and_access.sql`
   - `supabase/migrations/20261201020000_private_assignments_and_cheatsheet.sql`
   - `supabase/migrations/20261201030000_taquilla_wizard_catalog.sql`
   - `supabase/migrations/20261201040000_agent_currency_limits.sql`

   La primera migración reemplaza las políticas existentes de `public.checklist_data`
   para que restricciones permisivas anteriores no anulen los permisos. La segunda
   limita cada tarea de asignatura a quien la creó, al administrador y a la persona
   asignada; también convierte la chuleta en privada por usuario y agrega RPCs
   protegidas para listar usuarios y actualizar permisos como administrador. La
   tercera reserva la edición del catálogo de juegos del asistente de taquillas
   exclusivamente para el administrador. La cuarta reserva la edición de los
   límites por agente al administrador.
2. Comprueba en Supabase que `checklist_data`, `personal_tasks` y `bug_reports`
   estén incluidos en la publicación `supabase_realtime`.

El correo administrador está definido en la primera migración y al inicio del
script de `index.html`; si cambia, actualízalo en ambos lugares. Las fotos se
guardan en el bucket público `avatars` con permisos de escritura limitados a la
carpeta del usuario.

El asistente integrado es un buscador local: consulta los datos cargados que la
cuenta actual puede ver y ofrece un resumen general o resultados por categoría.
Las tareas personales y la chuleta solo se consultan para su dueño; la lista de
usuarios y permisos se limita al administrador y no incluye correos. No envía
datos a un proveedor de IA externo y borra la conversación al cambiar de cuenta.
También reconoce el número de fila visible de una tarea (por ejemplo, «¿cómo se
llama la tarea 1?») y expresiones como «máxima prioridad» para buscar tareas de
prioridad Alta.

La lista principal también resume las tareas en una pirámide por prioridad:
Alta arriba, Media en el centro y Baja en la base. Se actualiza al cambiar la
prioridad o el filtro de responsable.

Las prioridades de ayuda son independientes: desde **Prioridades de ayuda** se
pueden crear solicitudes, asignarlas a niveles editables y ordenarlos en su propia
pirámide azul. Las solicitudes se muestran como etiquetas compactas; al abrir una
etiqueta se pueden editar sus datos. Los cambios se comparten con el equipo.

El asistente de taquillas guarda cada configuración como un registro independiente
en `checklist_data`. El flujo es Datos y acceso, Juegos y comisiones, Límites, Cupos
y Deportes. Tripes y Animalitos solo solicitan porcentaje de venta; las comisiones
deportivas se filtran por monedas activas. Los límites de mínima jugada y máximo
por ticket se definen por moneda y aplican a todos los juegos; los límites de la
taquilla heredan los del agente y solo pueden restringirlos más. Los datos de monedas
apagadas quedan pausados. Incluye los juegos de Tripes y Animalitos de las referencias, más Parley;
el administrador puede agregar, renombrar o activar juegos desde la sección de
taquillas.

## Verificación y control de taquillas

La sección **Verificación de taquillas** es actualmente solo una estructura visual.
La carga de Excel, el mapeo de columnas, la validación, las consultas a Supabase y
la exportación todavía no están implementados. El esquema inicial usa
`public.taquillas` y `public.historial_verificaciones`; `taquillas.id` es texto para
conservar identificadores de Excel y servir como clave de actualización.

Ambas tablas tienen RLS activado y aún no tienen políticas, por lo que el cliente
no puede leerlas ni modificarlas hasta que se definan los permisos.

El directorio aparece al inicio de Taquillas especiales y tiene filtros combinables
por taquilla y agente, paginación progresiva y exportación CSV compatible con Excel.
En pantallas pequeñas, sus filas se adaptan a tarjetas; muestra identificador corto,
nombre, agente, monedas y fecha del último ajuste.

Los usuarios nuevos pueden editar el contenido compartido, pero no administrar
usuarios ni modificar horarios. El administrador puede cambiar ambos permisos
desde **Usuarios y permisos**. Las tareas personales y las chuletas están aisladas
por usuario; las tareas de asignatura solo son visibles para el emisor, el usuario
asignado y el administrador.

Los horarios se configuran como una cuadrícula semanal de lunes a domingo, con
hasta dos intervalos por día. Los horarios guardados con el formato anterior de
fecha e intervalo continúan apareciendo en la lista.
