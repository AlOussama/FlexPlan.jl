# KW 3 2013 — Wind-/PV-Zubau mit Jahresquote

Der technische Versuch verwendet die 168 chronologischen Originalstunden vom 14. bis 20. Januar 2013 und das Full37-Netz mit 37 Bussen. Das Modell optimiert Ausbau und Betrieb gemeinsam mit DC-Lastfluss und verlustfreier HGÜ.

## Modell und Parametrierung

- **Quote.** Die positive Einspeisung aus Onshore-Wind, Offshore-Wind (AC und DC) und PV muss mindestens den vorgegebenen Anteil der Last erreichen. Der gemeinsame Jahresfaktor 52 kürzt sich in dieser Nebenbedingung. Die Wochenlast beträgt 74,238588 TWh. 50 %, 60 % und 70 % entsprechen 37,119294, 44,543153 und 51,967012 TWh. Speicher und übrige Technologien sind nicht Teil des Zählers.
- **Ausbau.** Gas und Speicher verwenden die bestehenden ganzzahligen Blöcke und nodalen Ausbaugrenzen. GFL- und GFM-Batterien haben 25 MW und 100 MWh je Block. GFM kostet im Modell 20 % mehr. 37 Onshore-Wind- und 37 PV-Optionen haben kontinuierlichen Zubau bis zur nativen Differenz p_nom_max − p_nom. Der stündliche Dispatch ist durch p_max_pu × Zubau-MW begrenzt. Offshore-Wind ist Bestand.
- **gSCR.** Die G1-Variante verwendet die Gershgorin-Bedingung mit alpha = 1. Wind- und PV-Zubau sind GFL. Die verfügbare Zubauleistung geht stündlich in die GFL-Exposition ein. Für die Vergleichsvariante entfernt der Runner ausschließlich die 6.216 G1-Ungleichungen.
- **Zeit und Kosten.** Die Speicherbilanz verwendet physische Stunden und die bestehenden zyklischen Randbedingungen. Thermische Blockzustände beginnen mit null aktiven Blöcken. Das Horizontende ist frei. Die Zielfunktion zählt annualisierte Investitionskosten einmal und Wochenbetriebskosten inklusive Start und Stopp 52-mal. Die gebundenen PyPSA-2040-Kostensätze in EUR2025 betragen 120.717,1099 EUR/(MW·a) für Onshore-Wind und 40.441,7123 EUR/(MW·a) für PV. Die Grenzkosten betragen 0,015 und 0,01 EUR/MWh. Alle übrigen Sätze kommen aus der gebundenen KW‑3-Eingabe.

## Reproduktion

[Julia-Runner](../../scripts/paper_a/run_kw03_wind_pv_quota.jl) mit Julia 1.10.11 und Gurobi 12.0.3. Die Quellpfade lassen sich über PAPER_A_NATIVE_CSV und PAPER_A_COST_BRIDGE setzen. Rohdaten, Solverlogs und stündliche Ergebnisse liegen auf E:. Der Runner prüft Eingabe-Hashes und das technische Wochenmerkmal. Der KW‑3-Adapter verwendet den vollständigen G2-Vektorhash aus dem gebundenen Fall. Die Konstante im Consumer-Pin hat zwei Stellen zu wenig.

| Eingabe | SHA-256 bzw. Git-Commit |
|---|---|
| Producer | 1552bc7b53cd7121a3427f8d6025bc6056edd522 |
| Consumer-Modell | 58af8e217fe0b20a96ec82a55eba853a53d60f58 |
| AP1-Fall | e0f701dfaec2daf5e18170663640fc8ec4893fa5b887fec3aa8ed01f8f646ea2 |
| Full37-Quellmanifest | ec4986d4de0853f6a8188c0add991a139d014c247adee6cb960fae29416a4e9a |
| Generatorstamm | 20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8 |
| Verfügbarkeitsprofile | 45336cff93e75ffc9a1a5aae2bc3e8ad8f7054b2f8bcb267d25607c73cc45f46 |
| Zeitachse | 1dbf7e7d9522f6e43223b21a9e3a4a9a1c9314ef4866897a632c26512d95ddd4 |
| Kosten-Crosswalk | ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5 |

    julia --project=. --startup-file=no --threads=1 scripts/paper_a/run_kw03_wind_pv_quota.jl $case $caseSha $parentManifest $parentSha with_gscr 60 $outputOnE $seedDirectory 3000

Für den Gegenlauf without_gscr angeben. Der Zielordner muss auf E: existieren. Als Startordner in allen Läufen den ursprünglichen KW‑3-Ordner mit gurobi_feas_dispatch.csv und gurobi_feas_expansion.csv angeben. Der jeweilige LP-Startversuch fixiert diesen ganzzahligen Blockfahrplan vorübergehend. Wie bei 50 % minimiert der Startversuch mit gSCR die Kosten unter der Zielquote. Ohne gSCR maximiert er die Wind-/PV-Einspeisung. Eine gefundene Startlösung übergibt der Runner nur bei erfüllter Zielquote. Der Hauptsolve optimiert sämtliche Variablen wieder frei.

Der lokale Belegstamm ist E:/ResearchResults/FlexPlan_UC_GSCR/ORCH_FULL37_SEQUENTIAL_117_20261113_01/TECH_FULL37_KW03_2013_168H_20261114_01. Die numerischen Vergleichswerte stehen in [kw03_wind_pv_quota_results.json](kw03_wind_pv_quota_results.json).

## Bisheriger numerischer Stand

| Szenario | GuD / OCGT (GW) | Batterie GFL / GFM (GW) | Gasdispatch (TWh) | Gesamtkosten (Mrd. EUR2025) |
|---|---:|---:|---:|---:|
| Referenz mit G1 | 18,295 / 0 | 2,075 / 0 | 26,955 | 100,577 |
| Referenz ohne G1 | 18,219 / 0 | 1,750 / 0 | 26,948 | 100,530 |
| 50 % mit G1 | 2,045 / 5,100 | 0,875 / 3,100 | 5,121 | 109,428 |
| 50 % ohne G1 | 2,659 / 0 | 4,400 / 0 | 5,597 | 104,525 |

Die 50-%-Variante mit G1 endete mit einer zulässigen Lösung am Zeitlimit. Ihre kombinierte Lücke aus bester Lösung und stärkster Schranke desselben Modells beträgt 1,616 %. Die 50-%-Variante ohne G1 endete bei einer Lücke von 0,4165 % innerhalb der gesetzten Toleranz.

## 60 % und 70 %

| Szenario | GuD / OCGT (GW) | Batterie GFL / GFM (GW) | Onshore / PV (GW) | Gasdispatch (TWh) | Batterieausspeisung (GWh) | Gesamtkosten / Schranke (Mrd. EUR2025) | Lücke |
|---|---:|---:|---:|---:|---:|---:|---:|
| 60 % mit G1 | 0.818 / 15.600 | 3.750 / 6.850 | 814.040 / 82.341 | 2.643 | 385.4 | 131.511 / 126.104 | 4.1118 % |
| 60 % ohne G1 | 1.636 / 0.000 | 18.000 / 0.000 | 726.727 / 10.651 | 2.737 | 1058.7 | 118.622 / 118.618 | 0.0033 % |
| 70 % mit G1 | – | – | – | – | – | – / 154.337 | – |
| 70 % ohne G1 | 0.000 / 0.000 | 37.550 / 0.000 | 950.443 / 111.264 | 0.783 | 2820.7 | 140.724 / 140.707 | 0.0122 % |

60 % mit G1 und 70 % mit G1 endeten am Zeitlimit von 3.000 Sekunden. Bei 70 % mit G1 gab es keinen ganzzahligen Plan. 60 % und 70 % ohne G1 endeten innerhalb der Solvertoleranz. Der Startversuch für 70 % mit G1 endete numerisch ohne verwendbaren Start. Ohne G1 lieferte der feste Referenzfahrplan im Startversuch maximal 47,347 TWh und verfehlte damit die 70-%-Quote. Beide Hauptsolves liefen anschließend mit freien Ganzzahlvariablen.

Die Daten der 60-%- und 70-%-Versuche liegen unter WIND_PV_60_70_ANNUAL_05. Die vor der Startpunktkorrektur begonnenen Versuche in WIND_PV_60_70_ANNUAL_04 sind keine Vergleichseingänge.
