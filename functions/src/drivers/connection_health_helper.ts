import { Database, getDatabase } from "firebase-admin/database";
import { DriverState, DriverStatusEnum } from "../types/index";

export const HEARTBEAT_MAX_AGE_MS = 45_000;
export const LOCATION_MAX_AGE_MS = 45_000;
export const OFFLINE_GRACE_MS = 60_000;
const CLOCK_SKEW_MS = 5_000;

export interface DriverPresence {
  lastSeenAt: number;
  connections?: Record<string, { connectedAt: number; heartbeatAt: number }>;
}

export function isRecent(value: unknown, now: number, maxAge: number): boolean {
  return typeof value === "number" && Number.isFinite(value) && value >= 0 &&
    value <= now + CLOCK_SKEW_MS && now - value <= maxAge;
}

export function hasLiveConnection(
  presence: DriverPresence | undefined, now: number,
): boolean {
  return Object.values(presence?.connections || {}).some((connection) =>
    connection && isRecent(connection.heartbeatAt, now, HEARTBEAT_MAX_AGE_MS));
}

export function disconnectedBeyondGrace(
  presence: DriverPresence | undefined, now: number,
): boolean {
  if (hasLiveConnection(presence, now)) return false;
  // Legacy/missing presence is ineligible immediately; no trip is ever cleared.
  if (!presence ||
    !isRecent(presence.lastSeenAt, now, Number.MAX_SAFE_INTEGER)) {
    return true;
  }
  const connections = Object.values(presence.connections || {});
  const heartbeat = connections.reduce((latest, connection) => {
    const value = connection?.heartbeatAt;
    return isRecent(value, now, Number.MAX_SAFE_INTEGER) ?
      Math.max(latest, value) : latest;
  }, presence.lastSeenAt);
  // An explicit disconnect starts grace immediately. An open but suspended
  // connection first gets the heartbeat freshness allowance, then grace.
  const staleAt = connections.length ? heartbeat + HEARTBEAT_MAX_AGE_MS :
    presence.lastSeenAt;
  return now - staleAt >= OFFLINE_GRACE_MS;
}

interface PresenceState {
  drivers?: Record<string, DriverState>;
  driver_presence?: Record<string, DriverPresence>;
}

// Recheck health and assignment in the same scheduled reconciliation commit.
export async function expireDisconnectedDrivers(
  db: Database = getDatabase(), clock: () => number = Date.now,
): Promise<void> {
  const snapshot = await db.ref("drivers").orderByChild("status")
    .equalTo(DriverStatusEnum.AVAILABLE).get();
  const candidates = Object.keys(snapshot.val() || {});
  if (!candidates.length) return;
  await db.ref().transaction((current: PresenceState | null) => {
    if (!current) return current;
    const now = clock();
    const drivers = { ...current.drivers };
    for (const id of candidates) {
      const driver = drivers[id];
      if (driver?.status === DriverStatusEnum.AVAILABLE &&
        !driver.activeRideId &&
        disconnectedBeyondGrace(current.driver_presence?.[id], now)) {
        drivers[id] = { ...driver, status: DriverStatusEnum.OFFLINE };
      }
    }
    return { ...current, drivers };
  }, undefined, false);
}
