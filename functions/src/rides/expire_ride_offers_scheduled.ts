import "../config/firebase";
import { pubsub } from "firebase-functions/v1";
import { expireRideOffers } from "./end_ride_helper";

export const expireRideOffersFunction = pubsub.schedule("every 1 minutes")
  .onRun(async () => {
    await expireRideOffers();
  });
