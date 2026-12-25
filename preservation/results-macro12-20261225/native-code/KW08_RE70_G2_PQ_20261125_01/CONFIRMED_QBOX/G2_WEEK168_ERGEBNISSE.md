# G2-Wochenvergleich für KW 8/2013

Alle vier Varianten verwenden 168 gekoppelte Stunden vom 18. bis 24. Februar, eine Mindestquote von 70 % Wind/PV und die kontinuierliche Relaxation der Investitions- und Commitmentvariablen. Die Kosten sind in EUR 2025 annualisiert. Die Zielfunktion enthält die jährlichen Investitionskosten und die mit 8760/168 multiplizierten Betriebskosten dieser einen Woche.

| Netzmodell und gespeicherter Punkt | Solverstatus | Mrd. EUR 2025/Jahr | Wind/PV-Quote im gespeicherten Punkt | Max. P-Bilanzfehler | Aussage |
|---|---|---:|---|---:|---|
| [DC](../DC_REPLAY/independent_primal_replay.json) | OPTIMAL | 127,408222 | 70 % innerhalb der DC-Abnahmetoleranz | GOLD-Referenz reproduziert | Unabhängig bestätigte DC-Referenz |
| [LPAC, skalierter Lauf](LPAC_scaled/independent_qualification.json) | SUBOPTIMAL | 128,350670 | erfüllt | 0,0002140 MW | Physikalisch genauerer der beiden LPAC-Punkte, +0,73971 % zu DC |
| [LPAC, Vier-Thread-Lauf](LPAC_native_4threads/independent_qualification.json) | OPTIMAL | 128,350617 | erfüllt | 0,0508111 MW | Solver-Optimalitätsmeldung, PHS-Leistungsgrenze bei CH1 0 PHS in Stunde 159 um 0,034439 MW überschritten |
| [SOC-WR, erster isolierter Lauf](SOC-WR_native/independent_qualification.json) | OPTIMAL | 128,548460 | Fehlmenge 0,0030775 MWh | 0,0012339 MW | Thermische Überschreitung bis 0,0003471 MVA |
| [SOC-WR, engere Solvertoleranzen](SOC-WR_tight/independent_qualification.json) | SUBOPTIMAL | 128,548666 | erfüllt | 0,0009878 MW | Punkt mit erfüllter Quote, +0,89511 % zu DC |
| [QCRM](QCRM_mosek_conic/independent_termination_replay.json) | UNKNOWN, STALL | – | kein geprüfter Punkt | – | Wochenkosten und Machbarkeit offen |

**Numerische Einordnung.** Für LPAC und SOC-WR lassen sich die nachgerechneten Kostenpunkte bei identischer Annualisierung vergleichen. Alle vier AC-Punkte überschreiten die historische DC-Diagnoseschwelle von 0,0001 MW für den maximalen P-Bilanzfehler. Bei den hier für den physikalischen Vergleich ausgewählten Punkten LPAC_scaled und SOC-WR_tight ist die Wind/PV-Quote erfüllt. Die maximale Überschreitung der thermischen Leitungsgrenze beträgt bei beiden null. Die Solverstatus und Residuen tragen weder einen exakt machbaren AC-Optimalpunkt noch eine GOLD-gleichwertige Punktabnahme. Die Originalfehler der LPAC-Wirkflussgleichungen erreichen im skalierten Lauf 0,004054 MW. [LPAC-Originalprüfung](LPAC_scaled/original_model_check.json) · [SOC-WR-Originalprüfung](SOC-WR_tight/original_model_check.json)

**QCRM.** Gurobi lieferte auf der Woche in drei Einstellungen numerische Abbrüche ohne Punkt. Zwei Ipopt-Versuche wurden mit erhaltenem Log für den Wechsel auf einen anderen Start beziehungsweise Solver beendet. Der MOSEK-Import der rohen quadratischen Darstellung meldete Fehler 1293. Die äquivalente native Kegelaufgabe wurde unabhängig verifiziert. Nach 47 Iterationen meldete MOSEK Stillstand und unbekannten Lösungs- und Problemstatus. Daraus folgt kein Nachweis physikalischer Unzulässigkeit. Die unabhängige Prüfung reproduzierte sämtliche 8.736 Rotationskegel, alle 32.424 übrigen Kegel, linearen Zeilen, Grenzen und Kostenkoeffizienten. [Kegelprüfung](QCRM_mosek_conic/independent_acc_equivalence.json) · [Solverstatus](QCRM_mosek_conic/outcome.json)

**Anlagen und Leitungen.** Die genehmigte Q-Box beträgt ±0,4 MVAr je aktivem MW Nennleistung. Bei Blockanlagen skaliert sie mit der Online-Blockzahl. Bei neu angeschlossenem Wind/PV-Zubau zählt die zugebaute Leistung, bei den festen Reservoiren die verfügbare Nennleistung. Beide HGÜ-Enden haben je eine eigene Q-Variable mit Grenzen aus der ursprünglichen HGÜ-Nennleistung. Die Q-Box gilt auch bei P = 0. Die Blindlast verwendet induktiv cos φ = 0,98. Die Zweigflüsse, Winkelgrenzen und thermischen Grenzen beider Leitungsenden stammen aus der gewählten PowerModels-Formulierung. Alle 8.736 AC-Leitungsdatensätze der Woche sind gegenüber dem Ausgangsfall gleich. [Unabhängiger Datenabgleich](independent_case_qbox_replay.json)

**Code und Reproduktion.** Lokaler Integrationscommit `324cc48bc545b37be2dfaf2051febbb3e3a91417`, ursprünglicher Arbeitsstand `d04bc9c7dc5c7c6ce2f94bf41849d6f1a2469802`. Die Versuche entstanden während der Implementierung. Die jeweiligen Profil-Receipts dokumentieren die beim Modellaufbau verwendeten Dateihashes. 101/101 Prüfungen der AC-Netzregression bestanden. Die unabhängige Prüfung erfolgte durch `/root/qa_week`. [Tests](network_regression.log) · [Studienmatrix für die Folgeserie](PF_SCR_WEEK168_STUDIENMATRIX.md)

| Identität | SHA-256 |
|---|---|
| Vorbereiteter G2-Ausgangsfall | ae0f61e54e6aadfc1b4f3cde60f185bbe62c764fde84c96146d714c172b9d531 |
| AC-Fall mit bestätigten Q-Grenzen | 66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b |
| Unabhängige Fallprüfung | b9c65fc11527f778ffd8e5fe35548d6d7f290c594bdf8aaeb26e3979fd829d8a |
| LPAC-Original-MPS | 804ab7dffa9fe1d6cc32f275d4dc26319e650a63cdf538f0c432c9212b1422c8 |
| SOC-WR-Original-MPS | ed6784c5fc46648eafd7baa3ce2cad38f0f3ea8367de256ce43a8a5dd236d8f1 |
| QCRM-Original-MPS | f64c6c3edbfbc4a763787503b907be2200495ca880141f3d96fb9589b3516629 |
| QCRM-Kegelaufgabe | 3b0e28811586d87ae3dc8fbd90e45ec3a934003564422b20fa9440d7c79b0e0d |
| Unabhängige QCRM-Kegelprüfung | 89cd50b86ed23f3a32aa4f63fc1731e8133b232e687ce6dff5fd032f79ffd59b |

**Arbeitsspeicher.** Der erste LPAC-Versuch endete nach 320,57 s mit MEMORY_LIMIT. Windows-Ereignis 2004 um 22:21:57 MEZ belegt systemweite Speicherknappheit. Julia/Gurobi belegte zu diesem Zeitpunkt 3.741.605.888 Bytes virtuellen Speicher. Der spätere isolierte Vier-Thread-Solverlauf erreichte in 472,375 s den Status OPTIMAL. Sein Prozess-Spitzenwert im physischen Arbeitsspeicher betrug 861.351.936 Bytes (0,80 GiB). Das umfasst den Solver nach dem Beenden des Julia-Builders. [Erstabbruch](LPAC/outcome.json) · [Isolierter Lauf](LPAC_native_4threads/outcome.json)
