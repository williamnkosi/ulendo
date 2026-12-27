import "../config/firebase";
import { DocumentSnapshot, Firestore, getFirestore }
  from "firebase-admin/firestore";
import { Messaging } from "firebase-admin/messaging";
import { RideData } from "../types/ride";
import {
  notifyUserDevices, removeInvalidDevice,
} from "../shared/device_notification_helper";

export async function removeInvalidDriverDevice(
  observed: DocumentSnapshot, db: Firestore = getFirestore(),
): Promise<void> {
  return removeInvalidDevice(observed, db);
}

export async function notifyDriverOffer(
  uid: string, ride: Pick<RideData, "rideId" | "pickup">,
  firestore?: Firestore, sender?: Messaging,
): Promise<void> {
  return notifyUserDevices(
    "driver_devices",
    uid,
    {
      notification: {
        title: "New ride request",
        body: ride.pickup.address,
      },
      data: { rideId: ride.rideId },
    },
    "Driver",
    firestore,
    sender,
  );
}
