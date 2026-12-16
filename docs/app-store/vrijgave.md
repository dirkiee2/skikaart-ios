# Skikaart voor de App Store

Stand van de [controle in App Store Connect](https://github.com/dirkiee2/skikaart-ios/actions/runs/49801861378) op 16 december 2026. De controle las alleen gegevens. Ze deed geen inzending en veranderde geen velden.

## Wat er nog ontbreekt

| Onderdeel | Aangetroffen | Actie |
|---|---|---|
| iOS-versie | Concept 1.0, geen gekoppelde build bevestigd | Laat het versienummer overeenkomen met de definitieve build. Controleer vóór selectie of de build zichtbaar is voor App Review. |
| App-informatie | Ondertitel en privacy-URL leeg | Gebruik de [Nederlandse teksten](metadata.md). Controleer ook de primaire categorie. |
| Nederlandse versie | Beschrijving, trefwoorden, support-URL en copyright leeg | Vul de velden in en controleer het copyright en de contactgegevens. |
| Schermafbeeldingen | Geen Nederlandse afbeeldingen | Voeg de acht iPhone-afbeeldingen toe. Bekijk ook de bronvermeldingen. |
| App Review | Contact en notities niet bevestigd | Vul bereikbare contactgegevens in en gebruik de Engelse instructies. Maak voor een proef een nieuwe groep met fictieve namen. Houd de code van je eigen familie privé. |
| TestFlight | Eén interne tester met automatische toegang | Voor een familietest op meer toestellen zijn mogelijk extra testers nodig. Er zijn geen uitnodigingen verstuurd. |

De [supportpagina](https://ski-app.skikaart.workers.dev/support) en het [privacybeleid](https://ski-app.skikaart.workers.dev/privacy) waren op 16 december bereikbaar. Beide bevatten een contactlink.

## Op twee iPhones

- Test een wandeling met het scherm op slot. Controleer het batterijverbruik, de continuïteit van het spoor en de laatste meting. Vergelijk bij voorkeur dezelfde route en dezelfde instellingen. Een simulatie meet geen batterijverbruik op de berg.
- Controleer de kaart in vliegtuigstand na een herstart, ook na een onderbroken update. Test de blauwe 85, het hoogteprofiel en de route naar Filzsteinalm. Gebruik ter plaatse de borden voor actuele afsluitingen en lifttijden.
- Controleer vanaf de tweede telefoon of een snelbericht geen positie deelt. Zet live delen bewust aan en daarna weer uit. De laatste positie kan nog twaalf uur zichtbaar blijven. Controleer de tijd bij de stip.
- Volg alle teststappen uit `testflight-winter.md` voor de definitieve versie en controleer ook de leesbaarheid met grote tekst en in donker thema.

## Voor de eigenaar

- Controleer de App-privacyantwoorden met de [gegevensinventaris](gegevensinventaris.md), de voorwaarden van de leveranciers en het Xcode-privacyrapport. Bevestig de logbewaartermijn bij Cloudflare.
- Beoordeel bij de leeftijdsvragen de berichten en gedeelde inhoud in besloten groepen. Controleer de meldfunctie, het verwijderen van een lid en de toegezegde reactietijd van support.
- Controleer de prijs, beschikbaarheid, rechten op inhoud, exportvragen, overeenkomsten en EU-handelaarsstatus. Alleen de eigenaar kan de juiste bedrijfsgegevens en verklaringen bevestigen.
- Kies handmatige vrijgave als je het moment van publicatie zelf wilt bepalen. Controleer vlak voor een eventuele inzending de geselecteerde versie en alle waarschuwingen bij Apple.
