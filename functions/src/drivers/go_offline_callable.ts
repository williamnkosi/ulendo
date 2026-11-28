import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";
import { DriverStatusEnum } from "../types/index";
import { setDriverAvailability } from "./set_availability_helper";

export const goOfflineFunction = https.onCall(
  async (data: unknown, context) => {
    const uid = requireUid(context);
    return setDriverAvailability(uid, data, DriverStatusEnum.OFFLINE);
  },
);
