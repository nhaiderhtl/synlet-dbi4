# Spec Delta

## Purpose

Der Import bringt die Rohdaten aus `install.sh` (BioGRID, OMA, Essentialität, UniProt-ID-Brücke) vollständig und
nachvollziehbar in das SL-Schema, sodass Views und Abfragen auf einheitlich identifizierten Genen aufbauen können.

## ADDED Requirements

### Requirement: Import in ein frisch aufgesetztes Schema
Der Import MUST nur laufen, wenn die Tabellen GENE, GENE_ALIAS, PUBLICATION, INTERACTION und ORTHOLOGY leer sind und
SPECIES und INTERACTION_TYPE Seed-Daten enthalten. Sonst MUST er ohne Änderung abbrechen. Ein erfolgreicher Lauf MUST
als Ganzes bestätigt werden; scheitert er, MUST keine Zeile gespeichert bleiben.

#### Scenario: Frisches Schema
- **WHEN** nach `ddl.sql` und `seed.sql` der Import gestartet wird
- **THEN** sind danach alle 7 Tabellen gefüllt und der Import endet ohne Fehler

#### Scenario: Schon geladen
- **WHEN** der Import ein zweites Mal ohne vorheriges `ddl.sql` gestartet wird
- **THEN** bricht er mit einer Meldung ab, dass die Tabellen nicht leer sind, und ändert nichts

#### Scenario: Fehler mitten im Lauf
- **WHEN** der Import nach dem Einfügen der Gene an einem Datenbankfehler scheitert
- **THEN** sind alle 5 Datentabellen danach weiterhin leer

#### Scenario: Seed fehlt
- **WHEN** der Import direkt nach `ddl.sql` ohne `seed.sql` gestartet wird
- **THEN** bricht er mit einer Meldung ab, dass Spezies oder Interaktionsarten fehlen

### Requirement: Seed bestimmt Spezies und Interaktionsarten
Der Import MUST nur Interaktionen laden, deren PSI-MI-Code in INTERACTION_TYPE steht, und nur Gene, Interaktionen und
Orthologe von Spezies, die in SPECIES stehen. Neue Arten oder Spezies MUST ohne Änderung am Import geladen werden,
sobald ihre Seed-Zeile und ihre Rohdaten vorhanden sind.

#### Scenario: Art nicht im Seed
- **WHEN** die Rohdaten Interaktionen der Art MI:0915 (physical association) enthalten
- **THEN** wird keine davon geladen

#### Scenario: Art nachträglich im Seed
- **WHEN** MI:2371 mit `counts_as_sl = 'N'` im Seed ergänzt und neu geladen wird
- **THEN** sind die positiven genetischen Interaktionen aus den Rohdaten in INTERACTION

### Requirement: Bakterienstämme als eine Spezies
Interaktionen und Gene der *E. coli*-K-12-Stämme (Taxonomie 83333, 511145 MG1655, 316407 W3110, 595496 BW2952) MUST
der einen Spezies mit Taxonomie 83333 zugeordnet werden.

#### Scenario: W3110-Interaktion
- **WHEN** eine MITAB-Zeile mit `taxid:316407` auf beiden Seiten geladen wird
- **THEN** hat die Interaktion die `species_id` von *E. coli* K-12 (83333)

### Requirement: Nur Interaktionen innerhalb einer Spezies
Eine Interaktion MUST nur geladen werden, wenn beide Gene aus derselben geladenen Spezies stammen.

#### Scenario: Speziesübergreifende Messung
- **WHEN** eine Zeile ein menschliches Gen (9606) mit einem Ratten-Gen (10116) verbindet
- **THEN** wird sie nicht geladen und als verworfen gezählt

### Requirement: Gene über eine natürliche ID je Spezies
Mensch und Ratte MUST über die Entrez-ID identifiziert werden, *E. coli* über die UniProt-Accession. Dasselbe Gen aus
verschiedenen Quellen MUST genau eine Zeile in GENE ergeben. BioGRID-Zeilen, bei denen ein Gen diese ID nicht hat,
MUST verworfen und gezählt werden.

#### Scenario: Gen in mehreren Quellen
- **WHEN** Entrez 7298 in der SL-Datei, in MITAB, in OMA und in der Essentialitätsdatei vorkommt
- **THEN** gibt es genau ein menschliches Gen mit Alias `ENTREZ = '7298'`

#### Scenario: E. coli über Stammgrenzen
- **WHEN** ein W3110-Gen aus BioGRID und ein MG1655-Gen aus OMA dieselbe UniProt-Accession `P0A884` haben
- **THEN** gibt es genau ein *E. coli*-Gen mit Alias `UNIPROT = 'P0A884'`, mit Interaktionen und Ortholog

#### Scenario: E. coli ohne Accession
- **WHEN** eine *E. coli*-Interaktion auf einer Seite keine UniProt-Accession hat
- **THEN** wird sie nicht geladen und als verworfen gezählt

### Requirement: Orthologe ohne Entrez-ID zuordnen
Hat eine OMA-Seite keine Entrez-ID bzw. keine auflösbare Accession, MUST der Import ihre Canonical ID über
UniProt-Accessions und RefSeq-IDs (ohne Versionsnummer) einem schon bekannten Gen derselben Spezies zuordnen, wenn
genau ein Gen passt. Sonst MUST er ein Gen mit der OMA-ID als Schlüssel anlegen (Alias OMA).

#### Scenario: Zuordnung über RefSeq
- **WHEN** ein menschliches OMA-Protein ohne Entrez-ID die Canonical ID `NP_001009185.1` hat und BioGRID diese
  RefSeq-ID genau einem Gen zuordnet
- **THEN** zeigt das Ortholog auf dieses Gen, es entsteht kein neues Gen

#### Scenario: Keine Zuordnung möglich
- **WHEN** ein Ratten-Protein `RATNO00071` ohne Entrez-ID die Canonical ID `A0A8I6ANY2` hat, die kein bekanntes Gen trägt
- **THEN** gibt es ein Ratten-Gen mit Alias `OMA = 'RATNO00071'` und Symbol `A0A8I6ANY2`, und das Ortholog zeigt darauf

### Requirement: Alle Gene aus allen Quellen
Der Import MUST jedes Gen einer geladenen Spezies anlegen, das in BioGRID, OMA, der Essentialitätsdatei oder der
UniProt-Tabelle vorkommt, auch wenn es an keiner geladenen Interaktion beteiligt ist.

#### Scenario: Gen nur in OMA
- **WHEN** ein Ratten-Gen nur als Ortholog in OMA vorkommt
- **THEN** existiert es in GENE und ist über ORTHOLOGY mit dem menschlichen Gen verbunden

### Requirement: Symbole mit Fallback
Das Symbol MUST bei Mensch und Ratte aus BioGRID kommen (SL-Datei oder MITAB), bei *E. coli* aus der UniProt-Tabelle.
Gibt es dort keines, MUST das Symbol die Entrez-ID sein, bei *E. coli* ohne Entrez-ID die UniProt-Accession, bei Genen
mit OMA-ID als Schlüssel die Canonical ID aus OMA.

#### Scenario: Symbol aus BioGRID
- **WHEN** das menschliche Gen Entrez 7298 geladen wird
- **THEN** ist sein Symbol `TYMS`

#### Scenario: Ratten-Gen ohne BioGRID-Eintrag
- **WHEN** das Ratten-Gen Entrez 29261 in keiner BioGRID-Datei vorkommt
- **THEN** ist sein Symbol `29261`

### Requirement: Aliase
Für jedes Gen MUST der Import seine IDs und Namen als Aliase speichern: Entrez-IDs (ENTREZ), UniProt-Accessions
(UNIPROT), OMA-IDs (OMA) und Synonyme aus BioGRID (SYNONYM). Jeder Alias MUST pro Gen und Typ höchstens einmal
vorkommen.

#### Scenario: Synonym
- **WHEN** das menschliche Gen HM13 geladen wird
- **THEN** hat es den Alias `SYNONYM = 'H13'`

#### Scenario: Mehrere Entrez-IDs
- **WHEN** ein *E. coli*-Protein in OMA eine alte und eine neue Entrez-ID hat
- **THEN** hat das Gen beide als ENTREZ-Alias, aber nur eine Zeile in GENE

### Requirement: Essentialität
`is_essential` MUST bei menschlichen Genen aus der Essentialitätsdatei gesetzt werden (`Essential` → `Y`,
`Non-essential` → `N`). Gene, die dort fehlen, und Gene anderer Spezies MUST `NULL` haben.

#### Scenario: Gen nicht in der Datei
- **WHEN** ein menschliches Gen nicht in der Essentialitätsdatei steht
- **THEN** ist `is_essential` `NULL`

### Requirement: Menschliche SL-Daten zusammenführen
Interaktionen aus der SL-Datei (Version 5.0.263) und aus MITAB MUST über die BioGRID-Interaktions-ID zu einer Zeile
zusammengeführt werden. Zeilen nur aus der SL-Datei MUST als MI:2370 geladen werden. Durchsatz und Zelllinie MUST aus
der SL-Datei übernommen werden, wo vorhanden.

#### Scenario: In beiden Dateien
- **WHEN** eine BioGRID-ID in der SL-Datei und in MITAB vorkommt
- **THEN** gibt es genau eine Interaktion mit dieser `source_record_id`, mit Durchsatz und Zelllinie aus der SL-Datei

#### Scenario: Nur in der SL-Datei
- **WHEN** eine menschliche SL-Interaktion nur in der SL-Datei steht
- **THEN** ist sie mit Art MI:2370 geladen

#### Scenario: Nur in MITAB
- **WHEN** eine MI:2369-Interaktion nur in MITAB steht
- **THEN** ist sie geladen, Durchsatz und Zelllinie sind `NULL`

### Requirement: Werte nur aus den Quellen
Durchsatz, Score und Zelllinie MUST nur gesetzt werden, wenn die Quelle sie enthält; sonst `NULL`. Der Score MUST
unverändert aus der Quelle übernommen werden.

#### Scenario: E. coli-Durchsatz
- **WHEN** eine *E. coli*-Interaktion aus MITAB geladen wird
- **THEN** ist `throughput` `NULL`

#### Scenario: Score
- **WHEN** eine MITAB-Zeile `score:-20.0000002` enthält
- **THEN** ist `score` −20.0000002

#### Scenario: Zelllinie
- **WHEN** die Qualifikation der SL-Datei `Cell Line:  HELA` enthält
- **THEN** ist `cell_line` `HELA`

### Requirement: Paare passend zu den Constraints
Interaktionen MUST mit `gene_a_id < gene_b_id` gespeichert werden, egal in welcher Reihenfolge die Quelle die Gene
nennt. Interaktionen eines Gens mit sich selbst MUST verworfen und gezählt werden. Jede BioGRID-Interaktions-ID MUST
höchstens einmal geladen werden.

#### Scenario: Umgekehrte Reihenfolge
- **WHEN** die Quelle ein Paar als (B, A) mit `gene_id` von B größer als A liefert
- **THEN** ist es als (A, B) gespeichert

#### Scenario: Selbst-Interaktion
- **WHEN** eine Zeile dasselbe Gen auf beiden Seiten hat
- **THEN** wird sie nicht geladen und als verworfen gezählt

### Requirement: Veröffentlichungen
Jede PubMed-ID MUST genau eine Zeile in PUBLICATION ergeben, mit Erstautor und Jahr aus der Quelle (`"Babu M (2011)"`
→ `Babu M`, 2011). Jede Interaktion mit PubMed-ID MUST auf ihre Veröffentlichung verweisen.

#### Scenario: Geteilte Veröffentlichung
- **WHEN** 47.678 Interaktionen aus derselben Studie geladen werden
- **THEN** gibt es dafür genau eine Zeile in PUBLICATION, und alle verweisen darauf

### Requirement: Orthologe
Der Import MUST jedes OMA-Paar zwischen zwei geladenen Spezies als Zeile in ORTHOLOGY speichern, mit
`species_id_1 < species_id_2` und höchstens einmal pro Genpaar. Kein OMA-Paar darf wegen einer fehlenden ID verloren
gehen. Der OMA-Typ MUST in `ortholog_type` stehen; führen mehrere OMA-Paare zum selben Genpaar, gilt der eindeutigste
(`1:1` vor `1:n`/`m:1` vor `m:n`).

#### Scenario: Doppeltes Paar
- **WHEN** OMA dasselbe Paar wegen zweier Entrez-IDs zweimal listet
- **THEN** gibt es eine Zeile in ORTHOLOGY

#### Scenario: E. coli über die ID-Brücke
- **WHEN** ein OMA-Paar Mensch ↔ `THRC_ECOLI` geladen wird
- **THEN** verweist das Ortholog auf das *E. coli*-Gen mit der Accession, die die UniProt-Tabelle zu `THRC_ECOLI` nennt

#### Scenario: Ohne Entrez
- **WHEN** ein OMA-Paar Mensch ↔ Ratte keine Ratten-Entrez-ID hat
- **THEN** ist es trotzdem in ORTHOLOGY gespeichert (siehe „Orthologe ohne Entrez-ID zuordnen“)

#### Scenario: Ortholog-Typ
- **WHEN** das OMA-Paar `TALDO_HUMAN` ↔ `TALB_ECOLI` mit Typ `1:n` geladen wird
- **THEN** hat das Ortholog TALDO1 ↔ talB `ortholog_type = '1:n'`

#### Scenario: Alle Paare erhalten
- **WHEN** der Import endet
- **THEN** meldet der Bericht für OMA keine verworfenen Zeilen außer doppelten Genpaaren

### Requirement: Bericht
Am Ende MUST der Import pro Tabelle die Anzahl geladener Zeilen und pro Quelle und Grund die Anzahl verworfener Zeilen
ausgeben.

#### Scenario: Ausgabe nach dem Lauf
- **WHEN** der Import erfolgreich endet
- **THEN** stehen in der Ausgabe die Zeilenzahlen aller 7 Tabellen und die verworfenen Zeilen je Grund (z.B.
  „andere Spezies“, „keine ID“, „Selbst-Interaktion“, „Art nicht im Seed“)

### Requirement: Feste Version der SL-Datei
`install.sh` MUST die SL-Datei in Version 5.0.263 laden, nicht die jeweils neueste. Der Import MUST genau diese
Version verwenden.

#### Scenario: Neue BioGRID-Version erschienen
- **WHEN** BioGRID eine Version nach 5.0.263 veröffentlicht und `./install.sh --force` läuft
- **THEN** liegt danach `BIOGRID-SYSTEM-Synthetic_Lethality-5.0.263.tab3.txt.csv` vor

#### Scenario: Falsche Version auf der Platte
- **WHEN** nur die SL-Datei 5.0.264 vorhanden ist
- **THEN** bricht der Import mit einer Meldung ab, die auf `./install.sh --force` verweist
