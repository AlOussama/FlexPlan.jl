# Studienmatrix für Power-Flow- und SCR-Nebenbedingungen

KW 8 vom 18. bis 24. Februar 2013 umfasst 168 gekoppelte Stunden. Die Studie verwendet je Kombination dieselbe Wochenlast, mindestens 70 % Wind/PV, dieselbe kontinuierliche Relaxation von Commitment und Investitionen sowie dieselbe Kostenbasis in EUR 2025. Die AC-Zweiggleichungen und die thermischen Grenzen beider Leitungsenden erzeugt PowerModels. Die bestätigten Blindleistungsgrenzen gelten auch bei aktiven Anlagen mit P = 0.

| Netzmodell | BASE ohne SCR-Bedingung | G1, unskalierte Zeilen | G2, fest skalierte Zeilen | M2, feste Interaktionsmatrix |
|---|---|---|---|---|
| DC | GOLD-Referenz | GOLD-Referenz | GOLD-Referenz und unabhängiger Replay | SGOV145-Relaxation akzeptiert, 168 h, Quote, Last und Jahresfaktor geprüft |
| LPAC | neuer Lauf, Priorität 2 | neuer Lauf, Priorität 5 | zwei geprüfte Wochenpunkte, OPTIMAL und SUBOPTIMAL mit unterschiedlichen Originalresiduen | neuer Lauf, Priorität 6 |
| SOC-WR | neuer Lauf, Priorität 1 | neuer Lauf, Priorität 3 | zwei unabhängig geprüfte Wochenpunkte mit unterschiedlichen Residuen | neuer Lauf, Priorität 4 |

BASE gegen G2 liefert innerhalb jedes Netzmodells den Kosteneffekt der fest skalierten Netzstärkebedingung. Die beiden zusätzlichen Vergleiche untersuchen den Einfluss der Skalierung und der Modellierung mehrerer Einspeiser. Für G1 gilt stündlich M·1 ≥ 0, für G2 gilt M·r ≥ 0 mit demselben positiven Gewichtsvektor r in festgelegter Busreihenfolge. Die Kostenreihenfolge zwischen G1 und G2 ist offen. Für M2 gilt B·1 ≥ α·W·p. W stammt aus dem registrierten Referenzzustand und bleibt über die Netzformulierungen fest.

Vier DC-Ergebnisse liegen bereits vor. Die annualisierten Kosten in Mrd. EUR 2025 betragen 124,990 (BASE), 127,348 (G1), 127,408 (G2) und 128,109 (M2). Der M2-Originalreceipt bestätigt 168 Stunden, 71.058.866,10245 MWh Last, die 70-%-Quote und den Jahresfaktor 8760/168. Für die zwölf regulären Kombinationen fehlen sechs neue AC-Wochenläufe. [DC-M2-Originalreceipt](E:/ResearchResults/FlexPlan_UC_GSCR/SGOV145_20261121_01/M2/relaxed/run_summary.json)

## Weitere gezielte Varianten

| Kombination | Forschungsfrage | Voraussetzung |
|---|---|---|
| SOC-WR × G3 | Welche Portfolios und Kosten liefert das im geprüften symmetrischen Z-Matrix-Bereich zu G0 äquivalente Kantenkriterium? | Konische Darstellung und Originalresiduen jeder Kante und jedes Knotenbudgets prüfen. Die historischen G3-Wochenläufe lieferten keinen qualifizierten konischen unteren Kostenbound. |
| SOC-WR × LOCAL, zusätzliche Optimierungsvariante | Welche Lösung erlaubt eine separate lokale Bedingung B − α·pᵢ·eᵢeᵢᵀ ⪰ 0 je Einspeiseort und Stunde, und wo weicht sie vom Systemkriterium ab? | Bisher als stündliche Diagnose vorhanden. Für einen aktiven Wochenlauf sind eigene Builder-Anbindung, Prüfung der Inselbasis und geeigneter Solver erforderlich. |
| G0 als stündliche Auswertung aller gespeicherten Punkte | Erfüllt der jeweilige Punkt das exakte Matrixkriterium M ⪰ 0? | M aus den ursprünglichen Falldaten und Entscheidungen rekonstruieren. Eine Punktauswertung liefert kein separat optimiertes G0-Kostenminimum. |

M1 erfordert eine belegte positiv definite physische Untergrenze auf allen Inseln. M0 bleibt für diese Serie eine stündliche Diagnose im gültigen Inversenbereich. Die Modellgrößen für LOCAL und M2 begründen ohne Fehlerstrom- und Nennerkonvention keine Aussage über einen physischen Kurzschlussstrom. QCRM × G2 wurde ausgeführt und lieferte keinen geprüften Wochenpunkt. [G2-Wochenergebnisse](G2_WEEK168_ERGEBNISSE.md)

## Ausführung und Auswertung

Der aktuelle AC-Wochenrunner ist für G2 gebunden. Für BASE den vorhandenen NoGSCR-Builder verwenden und null aktive Netzstärkerestriktionen nachweisen. Block-Commitment, Betriebsgrenzen, Ausbau, Speicherchronologie, Zielfunktion und Wind/PV-Quote bleiben aktiv. Für G1 und M2 die bereits vorhandenen Methoden verwenden und die erzeugten Zeilen gegen die spezifizierten Koeffizienten prüfen. Für jedes Vergleichspaar müssen alle übrigen Eingaben sowie die Kostenrechnung übereinstimmen.

Je Punkt Kosten, tatsächlichen Erneuerbarenanteil, größten nodalen P- und Q-Bilanzfehler, Abweichungen der Zweiggleichungen, höchste MVA-Überschreitung, Q-Grenzen, SCR-Marge und Solverstatus berichten. Der historische DC-GOLD-Vergleich verwendet 0,0001 MW für die P-Bilanz und 0,0001 MWh für die Quotenabweichung. Zusätzliche AC-Residuen in ihren Originaleinheiten ausweisen. Mehrkosten als Minimum nur bei entsprechend qualifizierten Optima interpretieren. Bei übereinstimmendem Fall ist die BASE-Minimalkostenlösung eine Untergrenze für jede ergänzte Netzstärkerestriktion.

[DC-GOLD-Matrix](E:/ResearchResults/FlexPlan_UC_GSCR/PAPER_A_BUNDLE_20261123_GOLD01/02_FINAL_WEEK168_RESULT_MATRIX.csv) · [Formulierungsmatrix](E:/ResearchResults/FlexPlan_UC_GSCR/SGOV145_20261121_01/FORMULATION_MATRIX.csv) · [Historische Methodenabnahme](E:/ResearchResults/FlexPlan_UC_GSCR/SGOV145_20261121_01/FINAL_OUTCOMES.json) · [Freigeprüfter AC-Fall](AC_CASE/receipt.json)
