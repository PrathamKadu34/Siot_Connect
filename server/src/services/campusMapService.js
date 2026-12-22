import { randomId } from '../core/crypto.js';
import { Errors } from '../core/errors.js';
import { ROLES, assertInScope, requirePermission } from '../core/permissions.js';
import { assertPlainObject, validateRequiredString } from '../core/validation.js';
import { audit, nowIso, notify, paginate, resolveCreateDepartment } from './helpers.js';

const FACILITY_TYPES = new Set([
  'classroom', 'laboratory', 'staff_room', 'office', 'library', 'workshop', 'facility',
]);

function validateLocationFields(body, defaults = {}) {
  const building = validateRequiredString(body.building ?? defaults.building, 'building', 120);
  const roomNumber = validateRequiredString(body.roomNumber ?? defaults.roomNumber, 'roomNumber', 40);
  const rawFloor = body.floor ?? defaults.floor ?? 0;
  const floor = Number(rawFloor);
  if (!Number.isInteger(floor) || floor < -10 || floor > 100) {
    throw Errors.validation('floor must be an integer between -10 and 100', ['floor']);
  }
  const facilityType = body.facilityType ?? defaults.facilityType;
  if (!FACILITY_TYPES.has(facilityType)) {
    throw Errors.validation('Invalid facilityType', ['facilityType']);
  }
  const description = body.description === undefined
    ? String(defaults.description || '')
    : String(body.description).slice(0, 1000);
  return { building, roomNumber, floor, facilityType, description };
}

function notifyAdmins(repo, { eventType, title, body, departmentId }) {
  for (const admin of repo.list('users', (u) => u.role === ROLES.ADMIN)) {
    notify(repo, {
      userId: admin.id,
      departmentId: departmentId ?? null,
      eventType,
      title,
      body,
    });
  }
}

/** Lists approved public and own-department locations, with optional floor plan grouping. */
export function listLocations(ctx, repo) {
  const { actor, query } = ctx;
  requirePermission(actor, 'map.view');

  if (query?.departmentId && actor.role !== ROLES.ADMIN) {
    assertInScope(actor, { departmentId: query.departmentId });
  }

  let rows = repo.list('campusLocations');
  if (actor.role === ROLES.ADMIN) {
    if (query?.departmentId === 'public') rows = rows.filter((l) => l.departmentId === null);
    else if (query?.departmentId) rows = rows.filter((l) => l.departmentId === query.departmentId);
  } else {
    rows = rows.filter((l) => (l.departmentId === null || l.departmentId === actor.departmentId)
      && l.approvalStatus === 'approved');
    if (query?.departmentId) rows = rows.filter((l) => l.departmentId === query.departmentId);
  }

  if (query?.building) {
    rows = rows.filter((l) => l.building === query.building);
  }
  if (query?.facilityType) {
    rows = rows.filter((l) => l.facilityType === query.facilityType);
  }
  if (query?.q) {
    const term = String(query.q).trim().toLowerCase();
    rows = rows.filter((l) => [l.building, l.roomNumber, l.description, l.facilityType]
      .some((field) => String(field || '').toLowerCase().includes(term)));
  }
  if (query?.floor !== undefined && query.floor !== '') {
    const floor = Number(query.floor);
    if (!Number.isInteger(floor)) throw Errors.validation('Invalid floor filter', ['floor']);
    rows = rows.filter((l) => Number(l.floor) === floor);
  }

  const result = paginate(rows, query);
  if (query?.floor !== undefined && query.floor !== '') {
    const floor = Number(query.floor);
    const buildings = new Map();
    for (const location of rows) {
      if (!buildings.has(location.building)) {
        buildings.set(location.building, { building: location.building, floor, locations: [] });
      }
      buildings.get(location.building).locations.push(location);
    }
    return { ...result, floor, floorPlan: [...buildings.values()] };
  }
  return result;
}

/** Creates a location; Admin/HOD approve immediately, Staff suggestions stay pending. */
export function createLocation(ctx, repo) {
  const { actor, body: rawBody, ip } = ctx;
  const permission = actor.role === ROLES.ADMIN
    ? 'map.manage.institution'
    : actor.role === ROLES.HOD
      ? 'map.edit.department'
      : 'map.suggest.department';
  requirePermission(actor, permission);
  const body = assertPlainObject(rawBody);

  const fields = validateLocationFields(body);
  const departmentId = resolveCreateDepartment(actor, body.departmentId ?? null);
  repo.assertUnique(
    'campusLocations',
    (l) => !l.supersedesId && l.building === fields.building && l.roomNumber === fields.roomNumber,
    'A location with this building and room number already exists',
  );

  const immediatelyApproved = actor.role === ROLES.ADMIN || actor.role === ROLES.HOD;
  const timestamp = nowIso();
  const location = repo.insert('campusLocations', {
    id: randomId('loc'),
    ...fields,
    departmentId: departmentId ?? null,
    approvalStatus: immediatelyApproved ? 'approved' : 'pending',
    suggestedBy: immediatelyApproved ? null : actor.id,
    approvedBy: immediatelyApproved ? actor.id : null,
    approvedAt: immediatelyApproved ? timestamp : null,
    supersedesId: null,
    createdAt: timestamp,
  });

  if (!immediatelyApproved) {
    notifyAdmins(repo, {
      eventType: 'CAMPUS_LOCATION_SUGGESTED',
      title: 'New campus location suggestion',
      body: `${fields.building} ${fields.roomNumber} awaits approval.`,
      departmentId: location.departmentId,
    });
  }

  audit(repo, {
    action: immediatelyApproved ? 'CAMPUS_LOCATION_CREATED' : 'CAMPUS_LOCATION_SUGGESTED',
    actorUserId: actor.id,
    departmentId: location.departmentId,
    entityType: 'campusLocation',
    entityId: location.id,
    ipAddress: ip || null,
    metadata: { approvalStatus: location.approvalStatus },
  });
  return location;
}

/** Stores an edit suggestion as a new pending row without overwriting the approved record. */
export function suggestLocationEdit(ctx, repo) {
  const { actor, body: rawBody, params, ip } = ctx;
  requirePermission(actor, actor.role === ROLES.HOD ? 'map.edit.department' : 'map.suggest.department');
  const body = assertPlainObject(rawBody);

  const original = repo.findById('campusLocations', params?.id);
  if (!original) throw Errors.notFound('Campus location');
  assertInScope(actor, original);

  const fields = validateLocationFields(body, original);
  repo.assertUnique(
    'campusLocations',
    (l) => !l.supersedesId && l.id !== original.id
      && l.building === fields.building && l.roomNumber === fields.roomNumber,
    'A location with this building and room number already exists',
  );

  const suggestion = repo.insert('campusLocations', {
    id: randomId('loc'),
    ...fields,
    departmentId: original.departmentId ?? null,
    approvalStatus: 'pending',
    suggestedBy: actor.id,
    approvedBy: null,
    approvedAt: null,
    supersedesId: original.id,
    createdAt: nowIso(),
  });

  notifyAdmins(repo, {
    eventType: 'CAMPUS_LOCATION_EDIT_SUGGESTED',
    title: 'Campus location edit suggested',
    body: `Suggested update for ${original.building} ${original.roomNumber}.`,
    departmentId: suggestion.departmentId,
  });
  audit(repo, {
    action: 'CAMPUS_LOCATION_EDIT_SUGGESTED',
    actorUserId: actor.id,
    departmentId: suggestion.departmentId,
    entityType: 'campusLocation',
    entityId: suggestion.id,
    ipAddress: ip || null,
    metadata: { supersedesId: original.id },
  });
  return suggestion;
}

/** Admin approval: applies pending suggestions or approves pending new locations. */
export function approveLocation(ctx, repo) {
  const { actor, params, ip } = ctx;
  requirePermission(actor, 'map.manage.institution');

  const location = repo.findById('campusLocations', params?.id);
  if (!location) throw Errors.notFound('Campus location');
  assertInScope(actor, location);
  if (location.approvalStatus !== 'pending') {
    throw Errors.conflict('Location is not pending approval');
  }

  const timestamp = nowIso();
  let approved;
  if (location.supersedesId) {
    const original = repo.findById('campusLocations', location.supersedesId);
    if (!original) throw Errors.notFound('Original campus location');
    repo.assertUnique(
      'campusLocations',
      (l) => !l.supersedesId && l.id !== original.id
        && l.building === location.building && l.roomNumber === location.roomNumber,
      'A location with this building and room number already exists',
    );
    approved = repo.update('campusLocations', original.id, {
      building: location.building,
      roomNumber: location.roomNumber,
      floor: location.floor,
      facilityType: location.facilityType,
      description: location.description,
      departmentId: location.departmentId,
      approvalStatus: 'approved',
      approvedBy: actor.id,
      approvedAt: timestamp,
      updatedAt: timestamp,
    });
    repo.remove('campusLocations', location.id);
  } else {
    approved = repo.update('campusLocations', location.id, {
      approvalStatus: 'approved',
      approvedBy: actor.id,
      approvedAt: timestamp,
      updatedAt: timestamp,
    });
  }

  if (location.suggestedBy) {
    notify(repo, {
      userId: location.suggestedBy,
      departmentId: approved.departmentId,
      eventType: 'CAMPUS_LOCATION_APPROVED',
      title: 'Campus location approved',
      body: `${approved.building} ${approved.roomNumber} was approved.`,
    });
  }
  audit(repo, {
    action: 'CAMPUS_LOCATION_APPROVED',
    actorUserId: actor.id,
    departmentId: approved.departmentId,
    entityType: 'campusLocation',
    entityId: approved.id,
    ipAddress: ip || null,
  });
  return approved;
}

/** Admin-only deletion of a campus location. */
export function deleteLocation(ctx, repo) {
  const { actor, params, ip } = ctx;
  requirePermission(actor, 'map.manage.institution');
  const location = repo.findById('campusLocations', params?.id);
  if (!location) throw Errors.notFound('Campus location');
  assertInScope(actor, location);

  repo.remove('campusLocations', location.id);
  audit(repo, {
    action: 'CAMPUS_LOCATION_DELETED',
    actorUserId: actor.id,
    departmentId: location.departmentId,
    entityType: 'campusLocation',
    entityId: location.id,
    ipAddress: ip || null,
  });
  return { id: location.id, deleted: true };
}
