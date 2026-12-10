'use strict';

const { randomUUID } = require('crypto');
const { GetCommand, PutCommand } = require('@aws-sdk/lib-dynamodb');

const {
  ddb,
  HttpError,
  json,
  parseBody,
  requireGroup,
  text,
  wrap
} = require('./common');

const ESTADOS = ['operativa', 'suspendida', 'desviada'];
const RUTA_ID = /^[A-Za-z0-9_-]{1,40}$/;

// =====================================================
// VALIDACIÓN DE DATOS
// =====================================================

function validarRuta(body) {
  const paradas = body.paradas === undefined
    ? []
    : body.paradas;

  if (!Array.isArray(paradas) || paradas.length > 30) {
    throw new HttpError(
      400,
      '"paradas" debe ser una lista de hasta 30 nombres'
    );
  }

  const estado = body.estado === undefined
    ? 'operativa'
    : body.estado;

  if (!ESTADOS.includes(estado)) {
    throw new HttpError(
      400,
      `"estado" debe ser: ${ESTADOS.join(', ')}`
    );
  }

  return {
    nombre: text(body.nombre, 'nombre', {
      min: 3,
      max: 80
    }),

    origen: text(body.origen, 'origen', {
      min: 2,
      max: 80
    }),

    destino: text(body.destino, 'destino', {
      min: 2,
      max: 80
    }),

    horario: text(body.horario, 'horario', {
      max: 120,
      required: false
    }),

    tarifa: text(body.tarifa, 'tarifa', {
      max: 30,
      required: false
    }),

    paradas: paradas.map((p, i) =>
      text(p, `paradas[${i}]`, {
        min: 2,
        max: 80
      })
    ),

    estado
  };
}

// =====================================================
// CREAR RUTA
// =====================================================

async function crearRuta(event) {
  const user = requireGroup(event, 'empresa');
  const body = parseBody(event);

  const datos = validarRuta(body);

  const rutaId = `R-${randomUUID().slice(0, 8)}`;

  const ahora = new Date().toISOString();

  const item = {
    rutaId,
    ...datos,

    empresa:
      text(body.empresa, 'empresa', {
        max: 80,
        required: false
      }) || user.email || 'Empresa',

    empresaId: user.sub,

    createdAt: ahora,
    updatedAt: ahora
  };

  await ddb.send(
    new PutCommand({
      TableName: process.env.TABLE_RUTAS,
      Item: item,

      // Evita sobrescribir una ruta existente.
      ConditionExpression: 'attribute_not_exists(rutaId)'
    })
  );

  return json(201, item);
}

// =====================================================
// ACTUALIZAR RUTA
// =====================================================

async function actualizarRuta(event) {
  const user = requireGroup(event, 'empresa');

  const id = event.pathParameters &&
    event.pathParameters.rutaId;

  if (!id || !RUTA_ID.test(id)) {
    throw new HttpError(400, 'rutaId inválido');
  }

  // 1. Consultar la ruta.
  const actual = await ddb.send(
    new GetCommand({
      TableName: process.env.TABLE_RUTAS,
      Key: {
        rutaId: id
      }
    })
  );

  if (!actual.Item) {
    throw new HttpError(404, 'Ruta no encontrada');
  }

  // 2. Comprobar que pertenece a la empresa.
  if (actual.Item.empresaId !== user.sub) {
    throw new HttpError(
      403,
      'Esta ruta pertenece a otra empresa'
    );
  }

  const body = parseBody(event);

  // 3. Mantener los datos originales que no se modifican.
  const item = {
    ...actual.Item,

    ...validarRuta({
      ...actual.Item,
      ...body
    }),

    updatedAt: new Date().toISOString()
  };

  // 4. Guardar verificando nuevamente la propiedad.
  try {
    await ddb.send(
      new PutCommand({
        TableName: process.env.TABLE_RUTAS,
        Item: item,

        // Protección adicional:
        // DynamoDB comprueba la propiedad al momento de guardar.
        ConditionExpression:
          'attribute_exists(rutaId) AND empresaId = :empresaId',

        ExpressionAttributeValues: {
          ':empresaId': user.sub
        }
      })
    );

  } catch (err) {

    if (err.name === 'ConditionalCheckFailedException') {
      throw new HttpError(
        409,
        'La ruta cambió o dejó de pertenecer a esta empresa. Actualiza la información e inténtalo nuevamente.'
      );
    }

    throw err;
  }

  return json(200, item);
}

// =====================================================
// HANDLER PRINCIPAL
// =====================================================

const handler = wrap(async (event) => {

  switch (event.routeKey) {

    case 'POST /rutas':
      return crearRuta(event);

    case 'PUT /rutas/{rutaId}':
      return actualizarRuta(event);

    default:
      throw new HttpError(404, 'Ruta no encontrada');
  }

});

module.exports = { handler };
