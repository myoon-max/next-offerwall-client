// NEXT Offerwall Mediation for React Native. The types and the usage are in index.d.ts.
//
// Nothing in this file decides which offerwall opens. Settings, the decision, addresses, link rules, events and
// the web page screen are all done by the Android and iOS code underneath; this file passes calls on and runs
// the open calls the app registered.
import Native from './NativeNextOfferwall';

const openCalls = new Map();
// The same open calls by offerwall name (trimmed, lower case), for a button that names its own default offerwall.
const openCallsByName = new Map();
const tagCalls = new Map();
const cancelled = new Set();
let defaultOpenCall = null;
let lastNumber = 0;
let listening = false;

function warn(message, error) {
  try {
    console.warn('NextOfferwall: ' + message + (error === undefined ? '' : ' (' + String(error) + ')'));
  } catch (_) {
    // Nothing to do without a console.
  }
}

// Runs a call of the Android or iOS side. False when it did not arrive; never throws.
function pass(name, call) {
  try {
    if (Native == null) {
      warn(name + ': the native side of react-native-next-offerwall is not in this app build');
      return false;
    }
    listen();
    call();
    return true;
  } catch (error) {
    warn(name + ' could not be passed on', error);
    return false;
  }
}

function openDefaultHere(defaultWall) {
  // The button's own default offerwall when the app registered it, otherwise the one registered with isDefault.
  const own = defaultWall ? openCallsByName.get(defaultWall.trim().toLowerCase()) : null;
  const open = own != null ? own : defaultOpenCall;
  if (open == null) {
    warn('no default offerwall to open. Register the offerwall your button opens today: registerSdkWall(name, { isDefault: true, open })');
    return;
  }
  try {
    Promise.resolve(open()).catch((error) => warn('the default offerwall failed to open', error));
  } catch (error) {
    warn('the default offerwall failed to open', error);
  }
}

async function runOpenCall(id, number, tagNumber, decisionId) {
  try {
    const open = openCalls.get(number);
    if (open == null) {
      pass('failed', () => Native.failed(id, 'no_open_call'));
      return;
    }
    const tag = tagCalls.get(tagNumber);
    if (tag != null) {
      try {
        await tag(decisionId);
      } catch (error) {
        warn('the tag call failed', error);
      }
    }
    // The wait for this request ended and the default offerwall opened instead: the open call is skipped.
    if (cancelled.delete(id)) return;
    await open();
    pass('opened', () => Native.opened(id));
  } catch (error) {
    const reason = error != null && typeof error === 'object' && error.name ? String(error.name) : 'error';
    pass('failed', () => Native.failed(id, reason));
  }
}

// Takes the requests of the core one by one, for as long as the app runs.
function listen() {
  if (listening || Native == null) return;
  listening = true;
  const next = () => {
    Native.nextRequest().then(
      (text) => {
        try {
          const r = JSON.parse(text);
          if (r.kind === 'open') {
            // Not awaited: the answer goes back with "opened" or "failed" when the open call is done.
            runOpenCall(Number(r.id), Number(r.number), Number(r.tagNumber || 0), String(r.decisionId || ''));
          } else if (r.kind === 'cancel') {
            cancelled.add(Number(r.id));
            if (cancelled.size > 64) cancelled.delete(cancelled.values().next().value);
          }
        } catch (error) {
          warn('a request of the core could not be read', error);
        }
        next();
      },
      (error) => {
        // The native side stopped answering (for example the app is being closed). show() then opens the default offerwall here.
        listening = false;
        warn('requests of the core are no longer taken', error);
      },
    );
  };
  next();
}

export const NextOfferwall = {
  async init(options) {
    try {
      if (Native == null) {
        warn('init: the native side of react-native-next-offerwall is not in this app build');
        return;
      }
      listen();
      const o = options || {};
      await Native.configure(String(o.appId), String(o.appKey), o.baseUrl ? String(o.baseUrl) : '', o.debugLogging === true);
    } catch (error) {
      warn('init could not be passed on', error);
    }
  },

  setUserId(userId) {
    pass('setUserId', () => Native.setUserId(userId == null ? null : String(userId)));
  },

  setAdvertisingId(advertisingId) {
    pass('setAdvertisingId', () => Native.setAdvertisingId(advertisingId == null ? null : String(advertisingId)));
  },

  registerSdkWall(wall, options) {
    try {
      const o = options || {};
      if (typeof o.open !== 'function') {
        warn('registerSdkWall: "open" must be a function');
        return;
      }
      const number = ++lastNumber;
      openCalls.set(number, o.open);
      openCallsByName.set(String(wall).trim().toLowerCase(), o.open);
      if (o.isDefault === true) defaultOpenCall = o.open;
      pass('registerSdkWall', () => Native.registerSdkWall(String(wall), o.isDefault === true, number));
    } catch (error) {
      warn('registerSdkWall failed', error);
    }
  },

  setTag(wall, tag) {
    try {
      if (typeof tag !== 'function') return;
      const number = ++lastNumber;
      tagCalls.set(number, tag);
      pass('setTag', () => Native.setTag(String(wall), number));
    } catch (error) {
      warn('setTag failed', error);
    }
  },

  show(options) {
    let passedOn = null;
    // The offerwall this button opened before the integration; an empty text when the app did not pass it.
    let defaultWall = '';
    try {
      const placement = options != null && options.placement ? String(options.placement) : 'default';
      defaultWall = options != null && options.defaultWall ? String(options.defaultWall) : '';
      if (!pass('show', () => { passedOn = Native.show(placement, defaultWall); }) || passedOn == null) {
        openDefaultHere(defaultWall);
        return;
      }
      // The Android or iOS side has no screen to open from: open the default offerwall here.
      passedOn.then((ok) => { if (ok === false) openDefaultHere(defaultWall); }, () => openDefaultHere(defaultWall));
    } catch (error) {
      warn('show failed', error);
      if (passedOn == null) openDefaultHere(defaultWall);
    }
  },
};

export default NextOfferwall;
