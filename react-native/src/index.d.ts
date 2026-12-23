// NEXT Offerwall Mediation for React Native.
//
//   await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
//   NextOfferwall.setUserId(userId);
//   NextOfferwall.setAdvertisingId(adId);
//   NextOfferwall.registerSdkWall('tapjoy', { isDefault: true, open: () => showTapjoy() });
//   NextOfferwall.show({ placement: 'main' });

export type NextOfferwallInitOptions = {
  appId: string;
  appKey: string;
  /** Server address. Leave it out; set it only for tests against a local mock server. */
  baseUrl?: string;
  /** Prints detailed log lines with the tag "NextOfferwall". */
  debugLogging?: boolean;
};

/**
 * Opens an offerwall your app already has. Return (or resolve the returned promise) once the offerwall's own
 * show call has been made; do not wait for the offerwall to be closed.
 */
export type NextOfferwallOpen = () => void | Promise<void>;

/** Receives the decision ID right before the open call of the same offerwall runs. */
export type NextOfferwallTag = (decisionId: string) => void | Promise<void>;

export type NextOfferwallRegisterOptions = {
  /** Mark the offerwall your button opens today. */
  isDefault?: boolean;
  open: NextOfferwallOpen;
};

export type NextOfferwallShowOptions = {
  placement?: string;
  /**
   * For an app with more than one offerwall button: the name of the offerwall this button opened before the
   * integration. It opens for this button whenever a decision is not available (instead of the one registered
   * with isDefault). Leave it out for an app with one button.
   */
  defaultWall?: string;
};

/** NEXT Offerwall Mediation. No function here throws: whatever goes wrong, the default offerwall opens. */
export declare const NextOfferwall: {
  /** Step 2. Call once when the app starts. */
  init(options: NextOfferwallInitOptions): Promise<void>;
  /** Step 2. The ID your app uses for this user with its offerwalls. It is passed on unchanged. */
  setUserId(userId: string | null | undefined): void;
  /**
   * Step 2. The advertising ID (GAID on Android, IDFA on iOS) your app already reads.
   * This package does not read it and does not show the tracking prompt.
   */
  setAdvertisingId(advertisingId: string | null | undefined): void;
  /** Step 3. Registers an offerwall your app already opens, under the name set for it on the server. */
  registerSdkWall(wall: string, options: NextOfferwallRegisterOptions): void;
  /**
   * Optional. The tag call gets the decision ID right before the open call of the same offerwall runs
   * (an empty string when the offerwall opens without a decision).
   */
  setTag(wall: string, tag: NextOfferwallTag): void;
  /** Step 4. Call this where your button opened the offerwall before. */
  show(options?: NextOfferwallShowOptions): void;
};

export default NextOfferwall;
