import type {TurboModule} from 'react-native';
import {TurboModuleRegistry} from 'react-native';

// What the Android and iOS sides of this package offer to index.ts. Apps do not use this file.
export interface Spec extends TurboModule {
  configure(appId: string, appKey: string, baseUrl: string, debugLogging: boolean): Promise<boolean>;
  setUserId(userId: string | null): void;
  setAdvertisingId(advertisingId: string | null): void;
  registerSdkWall(wall: string, isDefault: boolean, number: number): void;
  setTag(wall: string, number: number): void;
  opened(id: number): void;
  failed(id: number, reason: string): void;
  // defaultWall: the offerwall this button opened before the integration; an empty text when the app did not pass it.
  show(placement: string, defaultWall: string): Promise<boolean>;
  // The next request of the core as JSON text: {"kind":"open","id":..,"number":..,"tagNumber":..,"decisionId":".."}
  // or {"kind":"cancel","id":..}. It waits until there is one.
  nextRequest(): Promise<string>;
}

export default TurboModuleRegistry.get<Spec>('NextOfferwall');
