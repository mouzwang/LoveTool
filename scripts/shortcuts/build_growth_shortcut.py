"""Generate the reviewable unsigned workflow; sign with `shortcuts sign` before bundling."""
import plistlib
from pathlib import Path
from uuid import uuid4

def uid(): return str(uuid4()).upper()
def action(identifier, **parameters):
    parameters.setdefault('UUID', uid())
    return {'WFWorkflowActionIdentifier': identifier, 'WFWorkflowActionParameters': parameters}
def output(action, name):
    return {'WFSerializationType': 'WFTextTokenAttachment', 'Value': {'Type': 'ActionOutput', 'OutputUUID': action['WFWorkflowActionParameters']['UUID'], 'OutputName': name}}
def text_output(action, name):
    return {'WFSerializationType': 'WFTextTokenString', 'Value': {'string': '\ufffc', 'attachmentsByRange': {'{0, 1}': output(action, name)['Value']}}}
def intent(name, **parameters):
    return action('com.yusir.ledgerreplica.' + name, AppIntentDescriptor={'TeamIdentifier': 'KXXSZPWFTF', 'BundleIdentifier': 'com.yusir.ledgerreplica', 'AppIntentIdentifier': name, 'Name': '爱情工具箱'}, **parameters)

dictation = action('is.workflow.actions.dictatetext', WFDictateTextLanguage='zh-CN', WFDictateTextStopListening='On Tap')
confirmation = action('is.workflow.actions.ask', WFAskActionPrompt='确认问题（可修改；取消不会发送）', WFAskActionDefaultAnswer=text_output(dictation, 'Dictated Text'), WFInputType='Text')
request = intent('NewGrowthRequestIntent')
question = intent('AskGrowthIntent', question=output(confirmation, 'Provided Input'), requestID=output(request, 'Result'), ShowWhenRun=False)
menu_id = uid()
workflow = {
    'WFWorkflowName': '问问过去的我',
    'WFWorkflowMinimumClientVersionString': '900', 'WFWorkflowMinimumClientVersion': 900,
    'WFWorkflowClientVersion': '3612.0.2.7',
    'WFWorkflowIcon': {'WFWorkflowIconStartColor': 4290932579, 'WFWorkflowIconGlyphNumber': 59410},
    'WFWorkflowTypes': ['NCWidget'], 'WFWorkflowInputContentItemClasses': [],
    'WFWorkflowOutputContentItemClasses': [], 'WFWorkflowImportQuestions': [],
    'WFWorkflowActions': [dictation, confirmation, request, question,
        action('is.workflow.actions.showresult', Text=text_output(question, 'Result')),
        action('is.workflow.actions.choosefrommenu', WFControlFlowMode=0, GroupingIdentifier=menu_id, WFMenuPrompt='下一步', WFMenuItems=['查看完整回答', '朗读', '结束']),
        action('is.workflow.actions.choosefrommenu', WFControlFlowMode=1, GroupingIdentifier=menu_id, WFMenuItemTitle='查看完整回答'),
        intent('OpenLatestGrowthAnswerIntent', requestID=output(request, 'Result')),
        action('is.workflow.actions.choosefrommenu', WFControlFlowMode=1, GroupingIdentifier=menu_id, WFMenuItemTitle='朗读'),
        action('is.workflow.actions.speaktext', WFText=text_output(question, 'Result'), WFSpeakTextLanguage='zh-CN', WFSpeakTextWait=True),
        action('is.workflow.actions.choosefrommenu', WFControlFlowMode=1, GroupingIdentifier=menu_id, WFMenuItemTitle='结束'),
        action('is.workflow.actions.choosefrommenu', WFControlFlowMode=2, GroupingIdentifier=menu_id)
    ]
}
Path('/tmp/growth-voice-unsigned.shortcut').write_bytes(plistlib.dumps(workflow, fmt=plistlib.FMT_BINARY))
print('/tmp/growth-voice-unsigned.shortcut')

fixture = dict(workflow)
fixture['WFWorkflowName'] = '成长快捷验收'
fixture_ask = intent('AskGrowthIntent', question='合成测试：又发生分歧，应该怎样沟通？', requestID='qa-synthetic:' + uid(), ShowWhenRun=False)
fixture['WFWorkflowActions'] = [fixture_ask, action('is.workflow.actions.showresult', Text=text_output(fixture_ask, 'Result'))]
Path('/tmp/growth-device-unsigned.shortcut').write_bytes(plistlib.dumps(fixture, fmt=plistlib.FMT_BINARY))
