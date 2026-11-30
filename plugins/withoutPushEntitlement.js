// Lokale meldingen (expo-notifications) hebben geen push-recht nodig. Dat recht ("aps-environment")
// kan alleen met een betaald Apple-ontwikkelaarsaccount; met een gratis Apple ID (Sideloadly)
// mislukt het ondertekenen als het erin staat. Daarom halen we het weg.
const { withEntitlementsPlist } = require("expo/config-plugins");

module.exports = function withoutPushEntitlement(config) {
  return withEntitlementsPlist(config, (cfg) => {
    delete cfg.modResults["aps-environment"];
    return cfg;
  });
};
