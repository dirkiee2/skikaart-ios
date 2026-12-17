# Skikaart met Xcode 27

De vier Apple-workflows gebruiken de GitHub-runner [xcode-27](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md). GitHub kiest de geïnstalleerde standaardversie binnen die reeks. Het script `scripts/check-xcode.sh` controleert de versie van Xcode en de SDK’s voor iPhone en Watch. De statuscontrole bij Apple en de losse TypeScript-controles blijven op Linux draaien.

De app blijft geschikt voor iOS 26 en watchOS 26. Controleer nieuwe API’s met `if #available` en behoud op oudere apparaten de bestaande bediening. Test beide versies op een echt toestel voordat je een functie afhankelijk maakt van achtergrondwerk, GPS of haptiek.

## Voorstel voor de volgende versies

### 1. Klaar voor morgen

Voeg naast de bestaande opdrachten voor het starten en stoppen van een skidag een opdracht toe om een bewaard gebied te controleren. Voor Zillertal Arena krijgt de gebruiker bijvoorbeeld ‘Kaart en pistes beschikbaar. Twee hoogtetegels ontbreken.’ Laat de gebruiker op wifi aanvullen en controleer daarna opnieuw welke gegevens echt op het toestel staan.

- Gebruik [LongRunningIntent](https://developer.apple.com/documentation/appintents/longrunningintent) op iOS 27 voor langer achtergrondwerk met voortgang. De gebruiker kan op iOS 26 dezelfde controle vanuit de app starten.
- Hergebruik de voortgang van `OfflineStore`. Controleer eerst of het kaartpakket bestaat. Vraag bevestiging voor een volledige download, want `retryMissing` kan ook een nieuw pakket ophalen.
- Test op wifi, onderbreek de verbinding, hervat en start de app opnieuw in vliegtuigmodus. Controleer ondergrond, pistes, liften, plekken en hoogteprofiel afzonderlijk. Een gedownloade kaart geeft geen actuele informatie over sluitingen.

### 2. Terug naar de juiste dalplek

Laat elk gezinslid een eigen dalstation, parkeerplaats of halte bewaren. Toon op de kaart één actie voor de terugweg. De bestaande dalfunctie kan een algemeen dalpunt kiezen. Laat de nieuwe actie altijd de naam van de gekozen bestemming en het ingestelde pisteniveau zien.

Gebruik de [nieuwe SwiftUI-werkbalken](https://developer.apple.com/documentation/updates/swiftui) op iOS 27 om ‘Terug’ zichtbaar te houden, ook bij grote tekst. De routefunctie zelf kan ook op iOS 26. Toon de geschatte duur en eventuele afhankelijkheid van liften. Zonder betrouwbare openingstijden kan de app geen laatste veilige vertrektijd geven.

Test met twee verschillende dalstations in Zillertal Arena en met ‘Alleen blauw’. Als er geen passende route is moet de app dat zeggen en de gekozen moeilijkheid behouden.

### 3. Pistebord herkennen

Laat iemand stilstaand een foto maken van een bord. Herken piste- en liftnamen, toon overeenkomsten uit de lokale kaart en laat de gebruiker de juiste plek kiezen. Gebruik de bestaande zoekfunctie als terugval. Probeer op geschikte iPhones [OCRTool](https://developer.apple.com/documentation/vision/ocrtool) met [Foundation Models](https://developer.apple.com/documentation/updates/foundationmodels). Gewone tekstherkenning via Vision is ook mogelijk zonder Apple Intelligence. Test met sneeuw, reflecties en dubbele nummers. Leid uit een foto geen actuele openstelling of veilige route af.

### 4. Op de pols

De eerste winst voor de Series 8 is een complicatie met de tijd van de afspraak en een tik om Skikaart te openen. Een complicatie kan ook op watchOS 26. Toon bij oude gegevens alleen het tijdstip van de laatste update. Bewaar geen namen of posities op de wijzerplaat. Apple vermeldt een [oplossing voor WidgetKit-complicaties](https://developer.apple.com/documentation/watchos-release-notes/watchos-27-release-notes) in watchOS 27. Controleer de werking op een gekoppelde Watch.

Overweeg daarna een optionele HealthKit-workout met [hartslagzones](https://developer.apple.com/documentation/healthkit/hkworkoutzonegroup) op watchOS 27. Dit vraagt een afzonderlijke toestemmingsstap, controle op dubbele trainingen en een batterijtest gedurende een volledige skidag. Houd gezondheidsgegevens buiten de familiegroep en laat de Garmin-import zelfstandig werken.
