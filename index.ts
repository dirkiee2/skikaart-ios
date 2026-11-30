import { registerRootComponent } from "expo";

// De achtergrondtaak voor het opnemen van een skidag moet bij het opstarten bekend zijn,
// ook als iOS de app op de achtergrond wekt zonder scherm.
import "./src/tracking/recorder";
import App from "./App";

registerRootComponent(App);
