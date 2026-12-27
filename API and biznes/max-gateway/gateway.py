"""Закрытый приём Webhook MAX. Ответы покупателям отправляет отдельный обработчик очереди."""
import datetime, hmac, json, os, urllib.request, urllib.error, uuid
from pathlib import Path

def read(name):
    value=Path('/run/secrets',name).read_text().strip()
    if len(value)<32 or not value.isascii():
        raise ValueError('Invalid service configuration')
    return value

SECRET=read('webhook')
KEY=read('bot')
GROUP=int(os.environ['MAX_GROUP_ID'])
if not GROUP or SECRET==KEY:
    raise ValueError('Invalid service configuration')

def normalize(update):
    kind=update['update_type']
    if kind not in ('message_created','message_callback'):
        return None
    message=update['message']
    recipient=message['recipient']
    callback=update['callback'] if kind=='message_callback' else None
    user=callback['user'] if callback else message['sender']
    uid=int(user['user_id'])
    if user.get('is_bot') or uid<=0:
        return None
    if recipient['chat_type']=='dialog':
        chat=uid
    elif recipient['chat_type']=='chat' and int(recipient['chat_id'])==GROUP:
        chat=GROUP
    else:
        return None
    event=dict(eventType=kind,chatId=chat,userId=uid,timestamp=datetime.datetime.fromtimestamp(update['timestamp']/1000,datetime.timezone.utc).isoformat())
    if callback:
        event.update(callbackId=callback['callback_id'],actionId=str(uuid.UUID(callback['payload'])))
    else:
        body=message['body']
        text=body.get('text') or ''
        if not text.lstrip().casefold().startswith('заказ:'):
            return None
        event.update(text=text,messageId=body['mid'],displayName=user.get('name') or user.get('first_name'))
    return event

def app(env,start):
    def reply(status):
        start(status,[('Cache-Control','no-store'),('Content-Length','0')])
        return [b'']
    if env.get('PATH_INFO')!='/webhooks/max' or env['REQUEST_METHOD']!='POST':
        return reply('404 Not Found')
    supplied=env.get('HTTP_X_MAX_BOT_API_SECRET','')
    if not supplied.isascii() or not hmac.compare_digest(supplied,SECRET):
        return reply('403 Forbidden')
    if env.get('CONTENT_TYPE','').split(';')[0].strip().lower()!='application/json':
        return reply('415 Unsupported Media Type')
    try:
        raw=env['wsgi.input'].read(131073)
        if len(raw)>131072:
            return reply('413 Payload Too Large')
        event=normalize(json.loads(raw))
    except (ValueError,TypeError,KeyError,AttributeError,OverflowError,OSError,RecursionError):
        return reply('400 Bad Request')
    if event:
        req=urllib.request.Request('http://sausage-api:8080/internal/v1/max/events',data=json.dumps(event).encode(),headers={'X-Bot-Key':KEY,'Content-Type':'application/json'})
        try:
            with urllib.request.urlopen(req,timeout=12) as result:
                if result.status!=200:
                    return reply('503 Service Unavailable')
        except urllib.error.HTTPError as error:
            if error.code not in (409,422):
                return reply('503 Service Unavailable')
            print('MAX event requires clarification:',error.code,flush=True)
        except OSError:
            return reply('503 Service Unavailable')
    return reply('200 OK')
