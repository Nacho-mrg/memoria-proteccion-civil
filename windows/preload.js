const { contextBridge, ipcRenderer: r, webUtils } = require('electron');
const api = { ruta: f => webUtils.getPathForFile(f), log: s => r.send('log', s), fin: c => r.send('fin', c), avance: f => r.on('avance', (_, p) => f(p)) };
for (const k of ['elegir', 'listar', 'leer', 'recurso', 'portada', 'manual', 'ocr', 'guardar', 'abrir', 'mostrar', 'consola', 'version', 'buscar', 'instalar', 'guardadas', 'guardaCopia', 'abreCopia', 'guardaLectura', 'quitaCopia', 'ocupa', 'desinstalar', 'eligeHistorico', 'leeExcel', 'historico', 'guardaHistorico', 'quitaHistorico', 'quitaAlteradas', 'revisados', 'guardaRevisados', 'ajustes', 'guardaAjustes', 'abreParte', 'guardaExcel', 'cuenta']) api[k] = (...a) => r.invoke(k, ...a);
contextBridge.exposeInMainWorld('pc', api);
