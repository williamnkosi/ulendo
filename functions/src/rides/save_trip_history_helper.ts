import "../config/firebase";
import { getFirestore } from "firebase-admin/firestore";
import { CompletedRide } from "../types/index";

export async function readTripHistory(
  rideId: string,
): Promise<CompletedRide | undefined> {
  const snapshot = await getFirestore().collection("rides").doc(rideId).get();
  return snapshot.exists ? snapshot.data() as CompletedRide : undefined;
}

export async function saveTripHistory(ride: CompletedRide): Promise<void> {
  const history = { ...ride };
  delete history.driverLocation;
  try {
    // Create once: concurrent completions must not rewrite the original time.
    await getFirestore().collection("rides").doc(ride.rideId).create(history);
  } catch (error) {
    const code = (error as { code?: number | string }).code;
    if (code !== 6 && code !== "already-exists") throw error;
    const saved = await readTripHistory(ride.rideId);
    if (!saved || saved.rideId !== ride.rideId ||
      saved.driverId !== ride.driverId || saved.riderId !== ride.riderId ||
      saved.status !== ride.status || saved.startedAt !== ride.startedAt ||
      saved.acceptedAt !== ride.acceptedAt ||
      saved.arrivedAt !== ride.arrivedAt) {
      throw new Error("Saved ride does not match this completion.");
    }
  }
}
