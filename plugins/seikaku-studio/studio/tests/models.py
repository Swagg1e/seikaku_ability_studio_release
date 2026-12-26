"""Offline guardrails for per-practice low-effort image model selection."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from engine import BASELINE, MODELS, Session, practice_model
from plugin import launch


def option(name, modality='image', effort='low'):
    return dict(model=name, inputModalities=[modality], supportedReasoningEfforts=[dict(reasoningEffort=effort)])


terra, sol = MODELS['terra'], MODELS['sol']
catalog = [option(BASELINE), option(sol), option(terra)]
assert practice_model(catalog) == terra
assert practice_model(catalog, 'sol') == sol
assert practice_model([option(terra)], 'sol') == terra
assert practice_model([option(sol), option(terra, effort='high')]) == sol
assert practice_model([option(sol), option(terra, 'text')]) == sol
assert practice_model([option(BASELINE)]) == BASELINE
try:
    practice_model([option(sol, effort='high')])
except RuntimeError:
    pass
else:
    raise AssertionError('high effort silently enabled')
assert practice_model(catalog,'astra')==BASELINE
for invalid in ('auto', 'other', [], None):
    try:
        launch(dict(preferred=invalid, company='test', profile='test'))
    except ValueError:
        pass
    else:
        raise AssertionError(invalid)
s = object.__new__(Session)
s.catalog, s.preferred, s.thread = catalog, terra, 'first'
s.choose('terra')
assert s.thread == 'first' and s.preferred == terra
s.choose('sol')
assert s.thread is None and s.preferred == sol
print('PASS Terra by default, Sol override, capability checks, fallback, invalid preferences, thread reset')
