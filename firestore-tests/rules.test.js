// Pruebas de firestore.rules contra el emulador de Firestore.
//
//   firebase emulators:exec --only firestore --project demo-fixo \
//     "npm --prefix firestore-tests test"
//
// Ver docs/ambientes-y-release.md.
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, test } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
} from 'firebase/firestore';

const hour = 60 * 60 * 1000;
const past = Timestamp.fromMillis(Date.now() - hour);
const future = Timestamp.fromMillis(Date.now() + 48 * hour);

const users = {
  admin: { nombre: 'Admin', correo: 'admin@fixo.mx', rol: 'admin', estadoCuenta: 'activa' },
  ana: {
    nombre: 'Ana López', correo: 'ana@fixo.mx', telefono: '7771112233',
    rol: 'residente', estadoCuenta: 'activa', viviendaId: 'viv-1',
  },
  otro: {
    nombre: 'Otro Residente', correo: 'otro@fixo.mx', rol: 'residente',
    estadoCuenta: 'activa', viviendaId: 'viv-2',
  },
  previo: {
    nombre: 'Residente anterior', correo: 'previo@fixo.mx', rol: 'residente',
    estadoCuenta: 'baja', viviendaId: null,
  },
  juan: {
    nombre: 'Juan Pérez', correo: 'juan@fixo.mx', rol: 'tecnico',
    estadoCuenta: 'activa', disponible: false,
  },
  pedro: {
    nombre: 'Pedro Ruiz', correo: 'pedro@fixo.mx', rol: 'tecnico',
    estadoCuenta: 'activa', disponible: true,
  },
  vencida: {
    nombre: 'Suspensión vencida', correo: 'vencida@fixo.mx', rol: 'residente',
    estadoCuenta: 'suspendida', suspendidaHasta: past, viviendaId: 'viv-3',
  },
  vigente: {
    nombre: 'Suspensión vigente', correo: 'vigente@fixo.mx', rol: 'residente',
    estadoCuenta: 'suspendida', suspendidaHasta: future, viviendaId: 'viv-4',
  },
};

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-fixo',
    firestore: { rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    for (const [uid, data] of Object.entries(users)) {
      await setDoc(doc(db, 'usuarios', uid), data);
    }
    await setDoc(doc(db, 'viviendas', 'viv-1'), { numero: '4B', activa: true, residenteActivoId: 'ana' });
    await setDoc(doc(db, 'viviendas', 'viv-2'), { numero: '5A', activa: true, residenteActivoId: 'otro' });
    // Registrada por el residente anterior; ahora la vivienda es de Ana.
    await setDoc(doc(db, 'incidencias', 'inc-1'), {
      folio: 1, nombre: 'Fuga', detalles: 'Gotea', viviendaId: 'viv-1',
      creadaPor: 'previo', tecnicoId: 'juan', estado: 'asignada',
    });
    await setDoc(doc(db, 'incidencias', 'inc-2'), {
      folio: 2, nombre: 'Luz', detalles: 'Sin luz', viviendaId: 'viv-2',
      creadaPor: 'otro', tecnicoId: null, estado: 'pendiente',
    });
    await setDoc(doc(db, 'incidencias', 'inc-3'), {
      folio: 3, nombre: 'Puerta', detalles: 'Rota', viviendaId: 'viv-1',
      creadaPor: 'ana', tecnicoId: 'juan', estado: 'resuelta', chatCerrado: true,
    });
    await setDoc(doc(db, 'incidencias', 'inc-1', 'mensajes', 'm1'), {
      autorId: 'juan', autorNombre: 'Juan Pérez', autorRol: 'tecnico', texto: 'Voy en camino', fecha: past,
    });
    await setDoc(doc(db, 'notificaciones', 'n-ana'), {
      usuarioId: 'ana', tipo: 'incidencia_asignada', titulo: 'Asignada', mensaje: '', refId: 'inc-1', leida: false, fecha: past,
    });
    await setDoc(doc(db, 'notificaciones', 'n-otro'), {
      usuarioId: 'otro', tipo: 'nueva_incidencia', titulo: 'Nueva', mensaje: '', refId: 'inc-2', leida: false, fecha: past,
    });
    await setDoc(doc(db, 'reportesConducta', 'inc-3_juan'), {
      folio: 1, incidenciaId: 'inc-3', reportanteId: 'juan', reportadoId: 'ana', estado: 'pendiente',
    });
    await setDoc(doc(db, 'contadores', 'incidencias'), { ultimoFolio: 3 });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const anonymous = () => env.unauthenticatedContext().firestore();

const notice = (usuarioId, extra = {}) => ({
  usuarioId, tipo: 'nueva_incidencia', titulo: 'Nueva incidencia', mensaje: 'Pendiente',
  refId: 'inc-9', leida: false, fecha: serverTimestamp(), ...extra,
});

describe('usuarios', () => {
  test('cada quien ve su perfil; un residente no ve a otros residentes', async () => {
    await assertSucceeds(getDoc(doc(as('ana'), 'usuarios', 'ana')));
    await assertFails(getDoc(doc(as('ana'), 'usuarios', 'otro')));
    await assertFails(getDoc(doc(anonymous(), 'usuarios', 'ana')));
  });

  test('técnicos y administradores son visibles; el técnico ve a los residentes', async () => {
    await assertSucceeds(getDoc(doc(as('ana'), 'usuarios', 'juan')));
    await assertSucceeds(getDoc(doc(as('ana'), 'usuarios', 'admin')));
    await assertSucceeds(getDoc(doc(as('juan'), 'usuarios', 'ana')));
    await assertSucceeds(getDocs(collection(as('admin'), 'usuarios')));
  });

  test('cualquiera puede consultar a los administradores activos, pero no buscar residentes por correo', async () => {
    await assertSucceeds(getDocs(query(collection(as('ana'), 'usuarios'),
      where('rol', '==', 'admin'), where('estadoCuenta', '==', 'activa'))));
    await assertFails(getDocs(query(collection(as('ana'), 'usuarios'),
      where('correo', '==', 'otro@fixo.mx'), limit(5))));
    await assertSucceeds(getDocs(query(collection(as('juan'), 'usuarios'),
      where('correo', '==', 'ana@fixo.mx'), limit(5))));
  });

  test('cada quien cambia sus datos de contacto, pero no su rol, vivienda ni cuenta', async () => {
    const db = as('ana');
    await assertSucceeds(updateDoc(doc(db, 'usuarios', 'ana'), { nombre: 'Ana L.', telefono: '7770000000' }));
    await assertSucceeds(updateDoc(doc(db, 'usuarios', 'ana'), { correoPendiente: 'nuevo@fixo.mx', enlaceCorreoEnviado: true }));
    await assertSucceeds(updateDoc(doc(db, 'usuarios', 'ana'), {
      correo: 'nuevo@fixo.mx', correoPendiente: deleteField(), enlaceCorreoEnviado: deleteField(),
    }));
    await assertFails(updateDoc(doc(db, 'usuarios', 'ana'), { rol: 'admin' }));
    await assertFails(updateDoc(doc(db, 'usuarios', 'ana'), { viviendaId: 'viv-2' }));
    await assertFails(updateDoc(doc(db, 'usuarios', 'ana'), { estadoConducta: 'bueno', reportesValidados: 0 }));
    await assertFails(updateDoc(doc(db, 'usuarios', 'ana'), { disponible: true }));
    await assertFails(updateDoc(doc(db, 'usuarios', 'otro'), { nombre: 'Hackeado' }));
  });

  test('el técnico cambia su disponibilidad; solo el administrador crea, edita y borra usuarios', async () => {
    await assertSucceeds(updateDoc(doc(as('juan'), 'usuarios', 'juan'), { disponible: true }));
    await assertFails(updateDoc(doc(as('juan'), 'usuarios', 'pedro'), { disponible: false }));
    await assertSucceeds(setDoc(doc(as('admin'), 'usuarios', 'nuevo'), { nombre: 'Nuevo', rol: 'residente', estadoCuenta: 'activa' }));
    await assertSucceeds(updateDoc(doc(as('admin'), 'usuarios', 'ana'), { estadoCuenta: 'suspendida', suspendidaHasta: future }));
    await assertSucceeds(deleteDoc(doc(as('admin'), 'usuarios', 'previo')));
    await assertFails(setDoc(doc(as('ana'), 'usuarios', 'falso'), { nombre: 'Falso', rol: 'admin', estadoCuenta: 'activa' }));
  });

  test('la cuenta solo se reactiva sola cuando la suspensión ya terminó', async () => {
    await assertSucceeds(updateDoc(doc(as('vencida'), 'usuarios', 'vencida'), { estadoCuenta: 'activa', suspendidaHasta: null }));
    await assertFails(updateDoc(doc(as('vigente'), 'usuarios', 'vigente'), { estadoCuenta: 'activa', suspendidaHasta: null }));
    await assertFails(updateDoc(doc(as('vencida'), 'usuarios', 'vencida'), { estadoCuenta: 'activa', suspendidaHasta: null, rol: 'admin' }));
  });
});

describe('viviendas', () => {
  test('todos con sesión las leen; solo el administrador las cambia', async () => {
    await assertSucceeds(getDoc(doc(as('ana'), 'viviendas', 'viv-2')));
    await assertFails(getDoc(doc(anonymous(), 'viviendas', 'viv-1')));
    await assertFails(updateDoc(doc(as('ana'), 'viviendas', 'viv-1'), { residenteActivoId: 'otro' }));
    await assertSucceeds(updateDoc(doc(as('admin'), 'viviendas', 'viv-1'), { residenteActivoId: null }));
  });
});

describe('incidencias', () => {
  test('el residente ve las de su vivienda, aunque las haya registrado otro', async () => {
    const db = as('ana');
    await assertSucceeds(getDocs(query(collection(db, 'incidencias'), where('viviendaId', '==', 'viv-1'))));
    await assertSucceeds(getDoc(doc(db, 'incidencias', 'inc-1')));
    await assertFails(getDoc(doc(db, 'incidencias', 'inc-2')));
    await assertFails(getDocs(query(collection(db, 'incidencias'), where('viviendaId', '==', 'viv-2'))));
    await assertFails(getDocs(query(collection(db, 'incidencias'), orderBy('folio', 'desc'), limit(1))));
  });

  test('el técnico ve solo las suyas; el administrador, todas', async () => {
    await assertSucceeds(getDocs(query(collection(as('juan'), 'incidencias'), where('tecnicoId', '==', 'juan'))));
    await assertSucceeds(getDocs(query(collection(as('juan'), 'incidencias'),
      where('tecnicoId', '==', 'juan'), where('estado', '==', 'resuelta'))));
    await assertFails(getDoc(doc(as('juan'), 'incidencias', 'inc-2')));
    await assertFails(getDocs(query(collection(as('pedro'), 'incidencias'), where('tecnicoId', '==', 'juan'))));
    await assertSucceeds(getDocs(collection(as('admin'), 'incidencias')));
  });

  test('el residente registra incidencias pendientes de su vivienda', async () => {
    const valid = {
      folio: 4, nombre: 'Fuga', tipo: 'agua', detalles: 'Gotea', viviendaId: 'viv-1',
      creadaPor: 'ana', tecnicoId: null, estado: 'pendiente',
    };
    const db = as('ana');
    await assertSucceeds(setDoc(doc(db, 'incidencias', 'nueva'), valid));
    await assertFails(setDoc(doc(db, 'incidencias', 'otra-vivienda'), { ...valid, viviendaId: 'viv-2' }));
    await assertFails(setDoc(doc(db, 'incidencias', 'a-nombre-de-otro'), { ...valid, creadaPor: 'otro' }));
    await assertFails(setDoc(doc(db, 'incidencias', 'ya-asignada'), { ...valid, estado: 'asignada', tecnicoId: 'juan' }));
    await assertFails(setDoc(doc(as('juan'), 'incidencias', 'del-tecnico'), { ...valid, creadaPor: 'juan' }));
    await assertFails(setDoc(doc(as('vigente'), 'incidencias', 'suspendida'), { ...valid, creadaPor: 'vigente', viviendaId: 'viv-4' }));
  });

  test('el técnico asignado atiende la incidencia, pero no la reasigna ni cambia sus datos', async () => {
    const db = as('juan');
    await assertSucceeds(updateDoc(doc(db, 'incidencias', 'inc-1'), { estado: 'en_proceso', fechaInicioAtencion: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db, 'incidencias', 'inc-1'), { solucion: 'Listo', evidenciasDespues: [], fechaSolucion: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(db, 'incidencias', 'inc-1'), { estado: 'resuelta', fechaResolucion: serverTimestamp(), chatCerrado: true }));
    await assertFails(updateDoc(doc(db, 'incidencias', 'inc-1'), { tecnicoId: 'pedro' }));
    await assertFails(updateDoc(doc(db, 'incidencias', 'inc-1'), { detalles: 'Otra cosa' }));
    await assertFails(updateDoc(doc(db, 'incidencias', 'inc-1'), { estado: 'rechazada' }));
    await assertFails(updateDoc(doc(as('pedro'), 'incidencias', 'inc-1'), { estado: 'en_proceso' }));
    await assertFails(updateDoc(doc(as('ana'), 'incidencias', 'inc-1'), { estado: 'resuelta' }));
    await assertSucceeds(updateDoc(doc(as('admin'), 'incidencias', 'inc-2'), { estado: 'asignada', tecnicoId: 'pedro' }));
  });
});

describe('chat de la incidencia', () => {
  test('lo leen el técnico asignado y el residente activo de la vivienda', async () => {
    const messages = (uid) => query(collection(as(uid), 'incidencias', 'inc-1', 'mensajes'), orderBy('fecha'));
    await assertSucceeds(getDocs(messages('ana')));
    await assertSucceeds(getDocs(messages('juan')));
    await assertFails(getDocs(messages('otro')));
    await assertFails(getDocs(messages('previo')));
    await assertFails(getDocs(messages('pedro')));
  });

  test('solo se envían mensajes propios, mientras la incidencia está activa, y no se editan', async () => {
    const message = (autorId) => ({ autorId, autorNombre: 'Ana', autorRol: 'residente', texto: 'Hola', fecha: serverTimestamp() });
    await assertSucceeds(setDoc(doc(as('ana'), 'incidencias', 'inc-1', 'mensajes', 'm2'), message('ana')));
    await assertFails(setDoc(doc(as('ana'), 'incidencias', 'inc-1', 'mensajes', 'm3'), message('juan')));
    await assertFails(setDoc(doc(as('ana'), 'incidencias', 'inc-3', 'mensajes', 'm4'), message('ana')));
    await assertFails(setDoc(doc(as('otro'), 'incidencias', 'inc-1', 'mensajes', 'm5'), message('otro')));
    await assertFails(updateDoc(doc(as('juan'), 'incidencias', 'inc-1', 'mensajes', 'm1'), { texto: 'Editado' }));
    await assertFails(deleteDoc(doc(as('juan'), 'incidencias', 'inc-1', 'mensajes', 'm1')));
  });

  test('cada quien solo guarda su última lectura', async () => {
    await assertSucceeds(setDoc(doc(as('ana'), 'incidencias', 'inc-1', 'lecturas', 'ana'), { fecha: serverTimestamp() }));
    await assertFails(setDoc(doc(as('ana'), 'incidencias', 'inc-1', 'lecturas', 'juan'), { fecha: serverTimestamp() }));
    await assertFails(getDoc(doc(as('ana'), 'incidencias', 'inc-1', 'lecturas', 'juan')));
  });
});

describe('reportes de conducta', () => {
  test('quien reporta ve los suyos; el administrador, todos', async () => {
    await assertSucceeds(getDoc(doc(as('juan'), 'reportesConducta', 'inc-3_juan')));
    await assertSucceeds(getDocs(query(collection(as('juan'), 'reportesConducta'),
      where('incidenciaId', '==', 'inc-3'), where('reportanteId', '==', 'juan'))));
    await assertFails(getDoc(doc(as('ana'), 'reportesConducta', 'inc-3_juan')));
    await assertSucceeds(getDocs(collection(as('admin'), 'reportesConducta')));
    // Saber que un reporte todavía no existe no expone nada.
    await assertSucceeds(getDoc(doc(as('ana'), 'reportesConducta', 'inc-3_ana')));
  });

  test('se levantan a nombre propio y solo el administrador los valida', async () => {
    const report = (reportanteId) => ({ folio: 2, incidenciaId: 'inc-3', reportanteId, reportadoId: 'juan', estado: 'pendiente' });
    await assertSucceeds(setDoc(doc(as('ana'), 'reportesConducta', 'inc-3_ana'), report('ana')));
    await assertFails(setDoc(doc(as('ana'), 'reportesConducta', 'inc-3_otro'), report('otro')));
    await assertFails(updateDoc(doc(as('juan'), 'reportesConducta', 'inc-3_juan'), { estado: 'validado' }));
    await assertSucceeds(updateDoc(doc(as('admin'), 'reportesConducta', 'inc-3_juan'), { estado: 'validado' }));
  });
});

describe('avisos', () => {
  test('cada quien ve y marca solo los suyos', async () => {
    await assertSucceeds(getDocs(query(collection(as('ana'), 'notificaciones'), where('usuarioId', '==', 'ana'))));
    await assertFails(getDocs(query(collection(as('ana'), 'notificaciones'), where('usuarioId', '==', 'otro'))));
    await assertFails(getDoc(doc(as('ana'), 'notificaciones', 'n-otro')));
    await assertSucceeds(updateDoc(doc(as('ana'), 'notificaciones', 'n-ana'), { leida: true }));
    await assertFails(updateDoc(doc(as('ana'), 'notificaciones', 'n-ana'), { titulo: 'Otro' }));
    await assertFails(updateDoc(doc(as('ana'), 'notificaciones', 'n-otro'), { leida: true }));
    await assertFails(deleteDoc(doc(as('ana'), 'notificaciones', 'n-ana')));
  });

  test('se crean para otros usuarios, siempre sin leer y con los campos del aviso', async () => {
    await assertSucceeds(setDoc(doc(as('ana'), 'notificaciones', 'a1'), notice('admin')));
    await assertFails(setDoc(doc(as('ana'), 'notificaciones', 'a2'), notice('admin', { leida: true })));
    await assertFails(setDoc(doc(as('ana'), 'notificaciones', 'a3'), notice('admin', { extra: 'x' })));
    await assertFails(setDoc(doc(anonymous(), 'notificaciones', 'a4'), notice('admin')));
  });
});

describe('contadores', () => {
  test('los folios solo avanzan de uno en uno', async () => {
    await assertSucceeds(setDoc(doc(as('ana'), 'contadores', 'incidencias'), { ultimoFolio: 4 }));
    await assertFails(setDoc(doc(as('ana'), 'contadores', 'incidencias'), { ultimoFolio: 10 }));
    await assertSucceeds(setDoc(doc(as('juan'), 'contadores', 'reportesConducta'), { ultimoFolio: 1 }));
    await assertFails(setDoc(doc(anonymous(), 'contadores', 'incidencias'), { ultimoFolio: 4 }));
  });
});
