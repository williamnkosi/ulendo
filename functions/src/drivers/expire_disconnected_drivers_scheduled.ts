import "../config/firebase";
import { pubsub } from "firebase-functions/v1";
import { expireDisconnectedDrivers } from "./connection_health_helper";

export const expireDisconnectedDriversFunction = pubsub
  .schedule("every 1 minutes")
  .onRun(async () => {
    await expireDisconnectedDrivers();
  });
