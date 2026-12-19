"""Sign an importable iOS Shortcut. No recipient or message in the file."""
import plistlib,subprocess,uuid
from pathlib import Path
out=Path(__file__).resolve().parents[1]/'build'/'SOS'
out.mkdir(parents=True,exist_ok=True)
def action(identifier,**params):
    return dict(WFWorkflowActionIdentifier=identifier,WFWorkflowActionParameters=dict(UUID=str(uuid.uuid4()).upper(),**params))
def intent(name):
    bundle="in.sidekick.voicehack"
    return action(bundle+'.'+name,AppIntentDescriptor=dict(AppIntentIdentifier=name,BundleIdentifier=bundle,Name='Sidekick',TeamIdentifier='2ZMPF42P6D'))
get=intent('GetSidekickAlert')
body=dict(WFSerializationType='WFTextTokenAttachment',Value=dict(Type='ActionOutput',OutputUUID=get['WFWorkflowActionParameters']['UUID'],OutputName='Pending SOS'))
send=action('is.workflow.actions.sendmessage',WFSendMessageContent=body,WFSendMessageActionShowWhenRun=False)
question=dict(ActionIndex=1,Category='Parameter',ParameterKey='WFSendMessageActionRecipients',Text='Choose your trusted SOS number. Use your own number for testing.')
shortcut=dict(WFWorkflowName='Sidekick SOS',WFWorkflowImportQuestions=[question],WFWorkflowActions=[get,send,intent('FinishSidekickAlert')],WFWorkflowTypes=[],WFWorkflowHasShortcutInputVariables=False,WFWorkflowIcon=dict(WFWorkflowIconStartColor=4282601983,WFWorkflowIconGlyphNumber=59771))
src=out/'template.shortcut'
src.write_bytes(plistlib.dumps(shortcut,fmt=plistlib.FMT_BINARY))
subprocess.run(['shortcuts','sign','--mode','anyone','--input',str(src),'--output',str(out/'Sidekick SOS.shortcut')],check=True)
