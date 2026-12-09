"""Generate the reviewable unsigned back-tap receipt workflow; sign with `shortcuts sign` before bundling.

The bundled file used to be committed as a signed binary with no generator, which made the
embedded bundle id impossible to change when the app was renamed. Keep this script as the
source of truth so the workflow can be regenerated whenever an identifier changes.
"""
import plistlib
from pathlib import Path
from uuid import uuid4

BUNDLE_ID = 'com.yusir.lovetool'
TEAM_ID = 'KXXSZPWFTF'
APP_NAME = '爱情工具箱'


def uid():
    return str(uuid4()).upper()


def action(identifier, **parameters):
    parameters.setdefault('UUID', uid())
    return {'WFWorkflowActionIdentifier': identifier, 'WFWorkflowActionParameters': parameters}


def output(act, name):
    return {
        'WFSerializationType': 'WFTextTokenAttachment',
        'Value': {
            'Type': 'ActionOutput',
            'OutputUUID': act['WFWorkflowActionParameters']['UUID'],
            'OutputName': name,
        },
    }


def intent(name, **parameters):
    return action(
        BUNDLE_ID + '.' + name,
        AppIntentDescriptor={
            'TeamIdentifier': TEAM_ID,
            'BundleIdentifier': BUNDLE_ID,
            'AppIntentIdentifier': name,
            'Name': APP_NAME,
        },
        **parameters,
    )


screenshot = action('is.workflow.actions.takescreenshot')
current_date = action('is.workflow.actions.date')

recognize = intent(
    'RecognizeReceiptIntent',
    image=output(screenshot, 'Screenshot'),
    triggerTime=output(current_date, 'Current Date'),
)

workflow = {
    'WFWorkflowName': '双击自动记账',
    'WFWorkflowMinimumClientVersionString': '900',
    'WFWorkflowMinimumClientVersion': 900,
    'WFWorkflowClientVersion': '3612.0.2.7',
    'WFWorkflowIcon': {
        'WFWorkflowIconStartColor': 463140863,
        'WFWorkflowIconGlyphNumber': 59511,
    },
    # Bound to Back Tap, so it must be runnable without opening Shortcuts.
    'WFWorkflowTypes': [],
    'WFQuickActionSurfaces': [],
    'WFWorkflowInputContentItemClasses': [],
    'WFWorkflowOutputContentItemClasses': [],
    'WFWorkflowImportQuestions': [],
    'WFWorkflowActions': [screenshot, current_date, recognize],
}

Path('/tmp/receipt-unsigned.shortcut').write_bytes(plistlib.dumps(workflow, fmt=plistlib.FMT_BINARY))
print('/tmp/receipt-unsigned.shortcut')
