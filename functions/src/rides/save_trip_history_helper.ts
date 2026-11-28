import "../config/firebase";
import { getFirestore } from "firebase-admin/firestore";
import { CompletedRide } from "../types/index";

export async function saveTripHistory(ride: CompletedRide): Promise<void> {
  await getFirestore().collection("rides").doc(ride.rideId).set(ride);
}
