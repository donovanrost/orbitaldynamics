#!/usr/bin/env python3
"""F5: replace private copies of the provider-result and source-station-calendar helpers
with calls to Communications.ProviderResult / Communications.SourceStationCalendar.

usage: dedupe_helpers.py FILE...   (idempotent; run from the repo root)
"""
import re, sys

REMOVE = {'provider_result_values', 'provider_result_artifact_value',
          'normalize_provider_result_artifact_fields', 'source_station_calendar_availability_candidates',
          'provider_result_map_value_keys'}
DEF = re.compile(r'^  (defp?|@[a-z_]+|alias|import|require|use)\b\s*([a-z_0-9?!]*)')
PR = 'OrbitalDynamics.Communications.ProviderResult'
SSC = 'OrbitalDynamics.Communications.SourceStationCalendar'


def strip_defs(lines):
    out, skipping = [], False
    i = 0
    while i < len(lines):
        ln = lines[i]
        m = re.match(r'^  defp (\w+)', ln)
        if m and m.group(1) in REMOVE:
            skipping = True
        elif skipping:
            if ln.startswith('end'):
                skipping = False
            elif ln.strip() == '' and i + 1 < len(lines) and DEF.match(lines[i + 1]):
                nm = re.match(r'^  defp (\w+)', lines[i + 1])
                if not (nm and nm.group(1) in REMOVE):
                    skipping = False
            elif DEF.match(ln) and not re.match(r'^  defp (\w+)', ln):
                skipping = False
        if not skipping:
            out.append(ln)
        i += 1
    return out


def add_alias(text, fq):
    short = fq.rsplit('.', 1)[1]
    if f'alias {fq}\n' in text or re.search(rf'alias {fq}\.?\{{', text) and False:
        return text
    m = re.search(r'^  alias ', text, re.M)
    if m:
        return text[:m.start()] + f'  alias {fq}\n' + text[m.start():]
    m = re.search(r'^defmodule .* do\n(  @moduledoc (false|"""\n(.*\n)*?  """)\n)?', text, re.M)
    return text[:m.end()] + f'\n  alias {fq}\n' + text[m.end():]


for path in sys.argv[1:]:
    text = open(path).read()
    orig = text
    text = ''.join(l + '\n' for l in strip_defs(text.split('\n')[:-1] if text.endswith('\n') else text.split('\n')))
    text = re.sub(r'\bsource_station_calendar_availability_candidates\(', 'SourceStationCalendar.availability_candidates(', text)
    text = re.sub(r'\bnormalize_provider_result_artifact_fields\(\)', 'ProviderResult.normalize_artifact_fields()', text)
    text = re.sub(r'(?<![.\w])provider_result_values\(', 'ProviderResult.values(', text)
    text = re.sub(r'(?<![.\w])provider_result_artifact_value\(', 'ProviderResult.artifact_value(', text)
    text = text.replace('&provider_result_values/1', '&ProviderResult.values/1')
    if 'SourceStationCalendar.' in text and 'SourceStationCalendar.' not in orig.replace('defp source_station', ''):
        text = add_alias(text, SSC)
    if 'ProviderResult.' in text and f'alias {PR}' not in text:
        text = add_alias(text, PR)
    open(path, 'w').write(text)
