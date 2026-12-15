# Arbeitsablauf: von den Rohdaten zur Gen-Mapping-Tabelle

## Ziel der Übung

Ein **Datenmodell in Oracle SQL**, das SL-Daten **beliebiger Spezies** verwalten kann. Geladen werden davon nur unsere
zugeteilten Spezies: Mensch, Ratte, *E. coli* K-12. Das Modell steht in [`docs/ERD.md`](ERD.md).

**Konkretes Ausgabeziel:** Für ein im Tumor **mutiertes menschliches Gen** (z.B. `H13`) liefert eine Abfrage die
**Liste menschlicher SL-Partner, die man ausschalten könnte**, jeweils mit **Wahrscheinlichkeit**. Die
Wahrscheinlichkeit ist der Anteil der Spezies, die das Paar stützen (beim Menschen direkt SL oder über Orthologe auf
das menschliche Paar abgebildet): Mensch + Ratte + *E. coli* ist wahrscheinlicher richtig als nur eine Spezies.
Ob das Zielgen allein schon **essentiell** ist (dann ungeeignet), wird zusätzlich angezeigt.

**Nicht Teil der Übung:** Laborexperimente und klinische Aussagen. Das Ergebnis sind **Hypothesen**, keine Beweise.

Die Schritte unten beschreiben, wie die Rohdaten in das Modell kommen. Die Tabellen aus Schritt 4 und 5 sind die
Grundlage für die Tabellen `GENE`, `GENE_ALIAS`, `ORTHOLOGY` und `INTERACTION` im ERD; das Ergebnis
berechnen dort Views.

## Überblick

```mermaid
flowchart TD
    subgraph R["0 · Rohdaten (data/install.sh)"]
        SL["BioGRID SL-Datei<br/>(alle Spezies, nur SL)"]
        ORG["BioGRID Organismus-Dateien<br/>Mensch · Ratte · E. coli"]
        OMA["OMA-Orthologe<br/>Mensch↔Ratte · Mensch↔E. coli<br/>+ NCBI-Orthologe Mensch↔Ratte"]
        IDM["UniProt-Tabelle E. coli MG1655<br/>(ID-Brücke)"]
        ESS["Essentialität Mensch"]
    end
    SL --> E1
    ORG --> E1
    E1["1 · Einlesen & vereinheitlichen<br/>eine Zeile = ein Genpaar, IDs statt Namen"]
    E1 --> E2["2 · SL-Paare pro Spezies<br/>Mensch: SL · E. coli: Score ≤ −20 · Ratte: keine"]
    OMA --> E3["3 · Orthologie-Tabelle<br/>Gen Mensch ↔ Gen Ratte / E. coli + Typ"]
    IDM --> E3
    E2 --> E4["4 · Gen-Mapping-Tabelle"]
    E3 --> E4
    ESS --> E4
    E4 --> E5["5 · Paar-Mapping-Tabelle<br/>beide Richtungen"]
    E2 --> E5
    E5 --> E6["6 · Einordnen & prüfen<br/>Kategorien, bekannte Paare wiederfinden"]
```

## Schritt 0: Rohdaten laden

`data/install.sh` (lädt nur, was fehlt; `--force` lädt alles neu; `data/clean.sh` löscht es wieder). Nichts davon wird committet.

| Ordner / Datei | Inhalt | Gen-ID |
|---|---|---|
| `BIOGRID-SYSTEM-5.0.263.tab3/…Synthetic_Lethality-5.0.263` | alle SL-Interaktionen, alle Spezies | Entrez |
| `BIOGRID-ORGANISM-4.4.225.mitab/…` | alle Interaktionen von Mensch, Ratte, *E. coli* K-12 | Entrez (+ UniProt in den Alt-IDs) |
| `OMA-Orthology/OMA-Pairs-HUMAN-RATNO.csv` | Orthologe Mensch ↔ Ratte (21.630 Paare) | Entrez ↔ Entrez |
| `OMA-Orthology/OMA-Pairs-HUMAN-ECOLI.csv` | Orthologe Mensch ↔ *E. coli* MG1655 (1.034 Paare) | Entrez ↔ UniProt-Name (`DNAK_ECOLI`) |
| `ID-Mapping/UniProt-ECOLI-MG1655.tsv` | *E. coli*: UniProt-Accession, UniProt-Name, Symbol, b-Nummer, Entrez | Brücke |
| `Essentiality/G-HumanEssential.tsv` | 18.528 Gene des Menschen: essentiell / nicht essentiell | Entrez |
| `NCBI-Orthology/NCBI-Orthologs-HUMAN-RATNO.tsv` | Orthologe Mensch ↔ Ratte aus NCBI `gene_orthologs` (16.912 Paare, alle 1:1), ergänzt OMA | Entrez ↔ Entrez |
| `NCBI-Orthology/Rattus_norvegicus.gene_info.tsv` | alle Gene der Ratte: Symbol, Synonyme, Beschreibung | Entrez |

**Versionen und Annahmen zu den Daten** (geprüft am 09.12.2026):

- **BioGRID-Versionen gemischt, wie in der Angabe:** SL-Datei 5.0.263, Organismus-Dateien 4.4.225. `data/install.sh` lädt
  die SL-Datei aus dem Release-Archiv, weil „Latest-Release“ weiterzieht (am 09.12.2026 schon 5.0.264, 13 Zeilen
  mehr, beim Menschen gleich viele).
- **OMA hat keine versionierten Downloads.** `oma_pairs.py` baut „Get Pairs“ von
  [genomePW](https://omabrowser.org/oma/genomePW/) über die OMA-API nach (die Webseite hat eine Cloudflare-Prüfung)
  und schreibt den Release nach `OMA-Orthology/OMA-VERSION.txt` (unsere Dateien: `All.May2026`). Als ID verwenden wir
  Entrez, weil BioGRID und die Essentialitätsliste Entrez verwenden.
- **Die Ratte hat in BioGRID 4.4.225 keine genetischen Interaktionen**, nur physische (MI:0915, MI:0407). Sie liefert
  keine SL-Belege und dient nur als Ziel der Übertragung (im Tiermodell testbar).
- ***E. coli* K-12: Genetische Interaktionen gibt es nur im Stamm W3110** (97.586 negativ, 88.907 positiv).
  MG1655, MC4100/BW2952 und die allgemeine K-12-Datei enthalten nur physische Interaktionen. Der einzige
  *E. coli*-Eintrag der SL-Datei ist ein Paar *E. coli* × Hefe und zählt nicht.
- **OMA führt keinen W3110-Stamm** (nur MG1655, BW2952, DH10B, DH1). Deshalb ist die UniProt-Brücke W3110 ↔ MG1655
  nötig.
- **OMA allein reicht für die Ratte nicht.** OMA bildet Haupt-Isoformen ab; ist die Haupt-Isoform eines menschlichen
  Gens keiner Entrez-ID zugeordnet, geht das Ortholog verloren (z.B. CSK ↔ CSK_RAT), und für manche Gene hat OMA gar
  kein Ratten-Ortholog (z.B. KRAS). Deshalb ergänzen die **NCBI-Orthologe** (Entrez ↔ Entrez) OMA für Mensch ↔ Ratte;
  die Herkunft steht in `ORTHOLOGY.source`. Abbildbare menschliche SL-Paare: 603 mit OMA, ~2.100 mit OMA + NCBI.
  NCBI versioniert die Dateien nicht, das Download-Datum steht in `NCBI-Orthology/NCBI-VERSION.txt`.
- **Ratten-Symbole** kommen aus NCBI `gene_info`; die BioGRID-Rattendatei kennt nur 3.639 Gene.

## Schritt 1: Einlesen und vereinheitlichen

Alle Interaktionen kommen in **ein gemeinsames Format** (eine Zeile = eine Messung):

`spezies | gen_a | gen_b | symbol_a | symbol_b | typ (SL / negativ genetisch / …) | score | studie | zelllinie`

- Nur Zeilen behalten, bei denen **beide Gene aus derselben Spezies** stammen (Taxonomie-Spalten).
- Gene über **IDs** führen, nie über Namen (der Namensvergleich war der Behelf im Notebook):
  - Mensch und Ratte: **Entrez-ID**.
  - *E. coli*: **UniProt-Accession** (z.B. `P18196`) aus den Alt-IDs.
    **Achtung:** Die BioGRID-Daten stammen vom Stamm **W3110**, OMA verwendet **MG1655**. Die Entrez-IDs der beiden
    Stämme sind verschieden (Überlappung: 0). Die UniProt-Accession ist in beiden Stämmen gleich, deshalb läuft der
    Abgleich darüber (3.870 von 3.875 W3110-Genen werden gefunden).
- Paare **richtungslos** machen (A–B = B–A), Mehrfachmessungen zusammenfassen (Anzahl Studien, stärkster Score).

## Schritt 2: SL-Paare pro Spezies

| Spezies | Was gilt als SL | Stand |
|---|---|---|
| Mensch | `Experimental System = Synthetic Lethality`, Taxonomie 9606 | ~2.200 Paare, 1.954 Gene ✅ |
| *E. coli* | negative genetische Interaktion (MI:2373) mit **Score ≤ −20** | ~25.800 Kandidaten ✅ |
| Ratte | keine SL-Daten in BioGRID | nur Ziel der Übertragung |

Für *E. coli* zusätzlich **alle gemessenen Paare** behalten (auch mit schwachem oder positivem Score). Nur so lässt sich
später unterscheiden: *„gemessen, nicht SL“* oder *„nie gemessen“*.

## Schritt 3: Orthologie-Tabelle

Aus den OMA-Dateien eine saubere Tabelle machen: `gen_mensch (Entrez) | gen_ziel | ortholog_typ`

- **Mensch ↔ Ratte:** direkt über Entrez (Zeilen ohne Entrez-ID fallen weg).
- **Mensch ↔ *E. coli*:** `Canonical ID ECOLI` (UniProt-Name) → `ID-Mapping` → UniProt-Accession.
- **Ortholog-Typ behalten:** `1:1` ist am verlässlichsten. Bei `1:n` / `m:n` gibt es Genkopien (Paraloge), die sich
  gegenseitig ersetzen können. SL kann dann verloren gehen oder neu entstehen.
- **Doppelte Zeilen entfernen:** Ein OMA-Protein kann mehrere Entrez-IDs haben (bei *E. coli* alte und neue NCBI-ID),
  deshalb stehen manche Paare mehrfach in der Datei.
- **OMA ist streng:** Es listet nur sichere Orthologe. Bei so entfernten Spezies fehlen deshalb auch bekannte
  Verwandte (z.B. *recA* ↔ *RAD51* steht nicht drin). Wenn zu wenig übrig bleibt, kann eggNOG als zweite Quelle dienen.
- Ein Beispiel, warum Namen täuschen: Das echte *E. coli*-Ortholog von menschlichem *ADA* heißt **`add`**, nicht `ada`.

## Schritt 4: Gen-Mapping-Tabelle → `v_orthology` + `queries.sql` Nr. 2

Ursprünglich als CSV geplant, jetzt als View berechnet. Eine Zeile pro menschlichem Gen, das in einem
SL-Paar vorkommt:

| Spalte | Beispiel |
|---|---|
| `entrez_mensch`, `symbol_mensch` | 7298, TYMS (Thymidylat-Synthase, Ziel des Krebsmedikaments 5-FU) |
| `entrez_ratte`, `symbol_ratte`, `typ_ratte` | 29261, Tyms, 1:1 |
| `uniprot_ecoli`, `symbol_ecoli`, `typ_ecoli` | P0A884, thyA, 1:1 |
| `essentiell_mensch` | ja / nein / unbekannt |
| `sl_partner_mensch` | Anzahl SL-Partner beim Menschen |
| `in_ecoli_daten_gemessen` | ja / nein |

Erste Zahlen: Von den 1.954 menschlichen SL-Genen haben **1.681** ein Ratten-Ortholog in OMA, nur **65** ein
*E. coli*-Ortholog. **433** gelten als essentiell.

## Schritt 5: Paar-Mapping-Tabelle → `v_sl_support` + `queries.sql` Nr. 3 und 4

Das ist die eigentliche Antwort auf die Frage „welche Gene passen wie?“. Eine Zeile pro Genpaar, in **beiden Richtungen**:

- **Mensch → andere:** jedes menschliche SL-Paar (A, B) über die Gen-Tabelle auf Ratte und *E. coli* abbilden.
- ***E. coli* → Mensch:** jeden *E. coli*-Kandidaten auf menschliche Paare abbilden, auch auf solche, die beim Menschen
  noch nicht als SL bekannt sind.

| Spalte | Bedeutung |
|---|---|
| `gen_a`, `gen_b` (Mensch) | das Paar |
| `sl_mensch`, `studien_mensch`, `zelllinien` | Beleg beim Menschen |
| `ratte_a`, `ratte_b`, `ratte_1zu1` | beide Gene als 1:1-Ortholog in der Ratte? → im Tiermodell testbar |
| `ecoli_a`, `ecoli_b`, `ecoli_score`, `ecoli_status` | `SL-Kandidat` / `gemessen, nicht SL` / `nicht gemessen` / `kein Ortholog` |
| `essentiell_a`, `essentiell_b` | allein schon lebenswichtig? |
| `kategorie` | siehe Schritt 6 |

Bei `1:n` / `m:n` entstehen pro Mensch-Paar mehrere Zeilen. Das ist so gewollt; die Spalte mit dem Typ zeigt es an.

## Schritt 6: Einordnen und prüfen

| Kategorie | Bedingung | Bedeutung |
|---|---|---|
| **konserviert** | SL beim Menschen **und** Ortholog-Paar in *E. coli* Score ≤ −20 | stärkster Beleg: SL über ~3 Mrd. Jahre Evolution erhalten |
| **Ratte testbar** | SL beim Menschen, beide Gene 1:1 in der Ratte | Hypothese fürs Tiermodell |
| **nur Mensch** | SL beim Menschen, nicht übertragbar oder nicht gemessen | Mensch-spezifisch oder ungeprüft |
| **neue Hypothese** | *E. coli*-Kandidat, beide Gene mit menschl. Ortholog, beim Menschen (noch) nicht als SL bekannt | Ideen für neue Experimente |
| ⚠ **essentiell** (Markierung) | Gen A oder B allein essentiell | kein SL-Angriffsziel im klassischen Sinn |

**Plausibilitätsprüfung:** Bekannte klinische SL-Paare, die in BioGRID stehen, müssen in der Tabelle auftauchen und
richtig eingeordnet sein: *BRCA1–PARP1*, *BRCA2–PARP1*, *SMARCA4–SMARCA2* (geprüft: in der SL-Datei enthalten).
Fehlt eins davon in der Tabelle, steckt ein Fehler im Abgleich. *ARID1A–ARID1B*, *MTAP–PRMT5* und *ENO1–ENO2* sind
dagegen bekannt, stehen aber **nicht** in BioGRID. Das zeigt, dass die Datenbank unvollständig ist.

## Danach (optional, über die Übung hinaus)

- **Krebsbezug von Gen A:** Fällt es in Tumoren häufig aus? (COSMIC Cancer Gene Census, OncoKB)
- **Hemmbarkeit von Gen B:** Gibt es ein Medikament dagegen? (DGIdb, ChEMBL)
- **Essentialität pro Zelllinie** (DepMap) statt einer Ja/Nein-Liste: zeigt Abhängigkeiten, die nur der Tumor hat.
