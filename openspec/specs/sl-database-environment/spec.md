# sl-database-environment Specification

## Purpose
Eine lokale Oracle-Datenbank in Docker, die jedes Teammitglied mit einem Befehl gleich aufsetzen kann und auf der
Schema-Skripte und Import laufen.

## Requirements

### Requirement: Datenbank mit einem Befehl starten
Das Projekt MUST eine Oracle-Datenbank (Version ≥ 12c) in Docker mit einem einzigen Befehl aus dem Projektordner
starten können. Es MUST ein Anwendungsschema geben, in dem `ddl.sql`, `seed.sql` und der Import laufen.

#### Scenario: Erster Start
- **WHEN** auf einem Rechner mit Docker der Start-Befehl aus dem README ausgeführt wird
- **THEN** ist die Datenbank nach dem Hochfahren erreichbar und das Anwendungsschema darf Tabellen anlegen

#### Scenario: Version
- **WHEN** im Anwendungsschema `SELECT banner FROM v$version` ausgeführt wird
- **THEN** ist die Version ≥ 12c

### Requirement: Daten überleben einen Neustart
Die Daten der Datenbank MUST einen Neustart des Containers überstehen.

#### Scenario: Container neu gestartet
- **WHEN** der Container nach dem Import gestoppt und wieder gestartet wird
- **THEN** sind alle geladenen Zeilen noch vorhanden

### Requirement: Verbindungsdaten außerhalb von Git
Passwörter und Verbindungsdaten MUST aus einer lokalen Datei kommen, die nicht committet wird. Eine Vorlage ohne echte
Passwörter MUST im Repository liegen. Import und Datenbank MUST dieselben Verbindungsdaten verwenden.

#### Scenario: Frischer Checkout
- **WHEN** jemand das Repository klont und die Vorlage zur lokalen Datei kopiert
- **THEN** starten Datenbank und Import ohne weitere Konfiguration

#### Scenario: Lokale Datei
- **WHEN** `git status` nach dem Anlegen der lokalen Verbindungsdatei ausgeführt wird
- **THEN** erscheint sie nicht als neue Datei
