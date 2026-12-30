"""Только для одноразового проекта Test-Secure.ps1 или Test-Secure.sh."""
import base64, json, os, re, secrets, ssl, subprocess, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from cryptography.hazmat.primitives.twofactor.totp import TOTP
from cryptography.hazmat.primitives import hashes
from verify_backup import SUMMARY, verify

home=Path(os.environ['SHOP_HOME'])
name=os.environ['COMPOSE_PROJECT_NAME']
if not re.fullmatch(r"shopguard[0-9a-f]{32}",name) or home.name!=name or os.environ["COMPOSE_FILE"]!="compose.secure.yaml" or not __debug__:
    raise SystemExit("Требуется изолированное окружение shopguard")
if (home/"max-token").stat().st_size or os.getenv('BOT_MODE') != 'mock':
    raise SystemExit("Требуется симулятор без токена MAX")
ctx=ssl.create_default_context(cafile=str(home/'tls.crt'))
owner_url="https://127.0.0.1:"+os.getenv("SHOP_PORT","9443")
hook_url="https://127.0.0.1:"+os.getenv("WEBHOOK_PORT","8443")
def secret(key):
    return (home/key).read_text().strip()
def request(url,body=None,headers=None,expect=200,method=None):
    req=urllib.request.Request(url,None if body is None else json.dumps(body).encode(),{'Content-Type':'application/json',**(headers or {})},method=method)
    try:
        with urllib.request.urlopen(req,context=ctx,timeout=12) as res:
            assert res.status==expect,(url,res.status,expect)
            return json.loads(res.read() or b'null')
    except urllib.error.HTTPError as error:
        if error.code!=expect:
            raise RuntimeError(f'{url} HTTP {error.code}, expected {expect}') from None

def compose(*args,data=None):
    return subprocess.run(['docker','compose',*args],input=data,stdout=subprocess.PIPE,check=True).stdout

def otp():
    return TOTP(base64.b32decode(secret('totp')),6,hashes.SHA1(),30).generate(int(time.time())).decode()

state=request(hook_url+'/health/ready')
assert state['mode']=='mock' and state['outboxEnabled'] and not state['pollingEnabled']
login=owner_url+'/api/v1/auth/login'
account={'userName':'owner','password':secret('owner')}
request(login,account,expect=401)
code=otp()
token=request(login,{**account,'code':code})['accessToken']
request(login,{**account,'code':code},expect=401)
print('TLS and two-factor authentication OK, replay rejected',flush=True)
def api(path,body=None,expect=200,method=None):
    return request(owner_url+'/api/v1/'+path,body,{'Authorization':'Bearer '+token},expect,method)
request(owner_url+'/internal/v1/max/catalog',expect=404)
request(owner_url+'/health/operations',expect=404)
catalog=api('products')
assert catalog['total']==12
price={p['name']:p for p in catalog['items']}
assert price['Ветчина']['pricePerKg']==640 and price['Дуэт']['pricePerKg']==670
assert price['Паштет печен.']['pricePerPiece']==140 and price['Паштет печен.']['pricePerKg'] is None
assert price['Грудинка на кости']['estimatedUnitWeightGrams'] is None
print('Syzran catalog OK: 12 products',flush=True)
drafts=api('recipes')['items']
assert len(drafts)==3 and all(not r['isActive'] for r in drafts)
assert api('ingredients')['total']==12
rub=next(r for r in drafts if r['productId']==price['Рубленая']['id'])
materials=api(f"recipes/{rub['id']}/calculate",{'grams':1200})
assert any(m['name']=='Мясо' and m['unit']=='Kg' and m['quantity']==1.36 for m in materials)
print('Recipe drafts and scaling OK',flush=True)
product=api('products',dict(name='Test',pricePerKg=500,estimatedUnitWeightGrams=250))['id']
ingredient=api('ingredients',dict(name='Test ingredient',unit='G'))['id']
api('recipes',dict(productId=product,name='Test',yieldGrams=1000,items=[dict(ingredientId=ingredient,quantity=600,unit='G')]))
pool=api('order-pools',dict(name='Test',products=[dict(productId=product)]))['id']
prefix=f'order-pools/{pool}/'
api(prefix+'open',{})
event={'update_type':'message_created','timestamp':int(time.time()*1000),'message':{'sender':{'user_id':123,'name':'Test'},'recipient':{'chat_id':int(os.environ['MAX_GROUP_ID']),'chat_type':'chat'},'body':{'mid':secrets.token_hex(8),'text':'Заказ: 4 test'}}}
url=hook_url+'/webhooks/max'
headers={'X-Max-Bot-Api-Secret':secret('webhook')}
request(url,event,expect=403)
request(url,event,{'X-Max-Bot-Api-Secret':'invalid'},403)
request(url,dict(event,oversized='x'*132000),headers,413)
request(url,event,headers)
request(url,event,headers)
def fixture():
    rows=[json.loads(row) for row in compose('exec','-T','sausage-maxbot','sh','-c','if test -f /tmp/fixture.jsonl; then cat /tmp/fixture.jsonl; fi').splitlines()]
    targets={}
    for row in rows:
        if row['target']:targets[row['mid']]=row['target']
        else:row['target']=targets.get(row['mid'])
    return rows
def button(label,target=None):
    for attempt in range(24):
        for row in reversed(fixture()):
            if target and row['target']!=str(target):continue
            for attachment in row['body'].get('attachments',[]):
                for line in attachment['payload'].get('buttons',[]):
                    for btn in line:
                        if btn['text']==label and 'payload' in btn:return row['mid'],btn['payload']
        time.sleep(.25)
    raise RuntimeError('No button '+label)
def click(label,uid,chat):
    mid,payload=button(label,chat)
    data={'update_type':'message_callback','timestamp':int(time.time()*1000),'message':{'recipient':{'chat_id':chat,'chat_type':'dialog' if uid==chat else 'chat'},'body':{'mid':mid}},'callback':{'user':{'user_id':uid},'callback_id':secrets.token_hex(8),'payload':payload}}
    request(url,data,headers)
    return data
def private(uid,text):
    request(url,dict(update_type='message_created',timestamp=int(time.time()*1000),message=dict(sender=dict(user_id=uid),recipient=dict(chat_type='dialog',chat_id=uid),body=dict(mid=secrets.token_hex(8),text=text))),headers)
def contacts(uid):
    for value in ['Иван','Тестов',f'+79000000{uid:03d}',f'Сызрань, Тестовая {uid}']:
        private(uid,value)
    click('Подтвердить заказ',uid,uid)
def approve(record):
    assert record['status']=='PendingReview'
    accepted=api(f"orders/{record['id']}/review",dict(approve=True,updatedAt=record['updatedAt']))
    assert accepted['status']=='Confirmed' and accepted['confirmedAt']
def wait_text(target,text):
    for attempt in range(25):
        if any(row['target']==str(target) and text in row['body']['text'] for row in fixture()):return
        time.sleep(.25)
    raise RuntimeError(f'Expected notification missing for test user {target}: {text}')
orders=api(prefix+'orders')
assert orders['total']==1
order=orders['items'][0]
group=int(os.environ['MAX_GROUP_ID'])
click('Подтвердить',124,group)
assert api('orders/'+str(order['id']))['status']=='Draft'
confirmed=click('Подтвердить',123,group)
request(url,confirmed,headers)
private(123,'/delivery')
contacts(123)
assert not api(prefix+'production-plan') and not api(prefix+'shopping-list')
api(prefix+'close',{},409)
# After approval the outbox intentionally suppresses obsolete review notices.
wait_text(123,'На рассмотрении')
approve(api('orders/'+str(order['id'])))
wait_text(123,f"Заказ №{order['id']} принят")
print('MAX fixture OK, one confirmed order',flush=True)
def read(n):
    start=time.monotonic()
    value=api('analytics/dashboard')
    assert value['orders']==1
    return (time.monotonic()-start)*1000
with ThreadPoolExecutor(max_workers=8) as workers:
    pending=[workers.submit(read,n) for n in range(120)]
    api(prefix+'close',{})
    times=sorted(f.result() for f in pending)
assert api(prefix+'shopping-list')[0]['quantity']==600
print('Dashboard 120/120, parallelism 8, p95 %.0f ms, max %.0f ms'%(times[113],times[-1]),flush=True)
def restore_snapshot():
    before = json.loads(compose(
        'exec', '-T', 'sausage-postgres', 'psql', '-XAt', '-U', 'shop', '-d', 'sausage',
        '-v', 'ON_ERROR_STOP=1', '-c', SUMMARY))
    result = compose('exec', '-T', 'operations', 'sh', '/opt/worker.sh', 'backup')
    filename = Path(result.decode().strip()).name
    assert re.fullmatch(r'shop-[0-9]{8}T[0-9]{6}Z-[A-Za-z0-9]+\.dump\.age', filename)
    archive = home / 'backups' / filename
    after = verify(archive, home / 'restore.agekey')
    assert before == after, (before, after)
    assert after['owners'] == 1 and after['orders'] > 0
    print('Encrypted backup, offline restore and comparison OK', after, flush=True)
    return after

assert restore_snapshot()['orders'] == 1
compose('restart','sausage-api')
for _ in range(30):
    time.sleep(1)
    try:
        if api('auth/me')['userName']=='owner':break
    except (OSError,RuntimeError):pass
else: raise RuntimeError('Session was not preserved')
print('Data Protection across restart OK',flush=True)
wait_text(group,'Открыт сбор')
wait_text(group,'закрыт')
api(prefix+'start-production',{})
path='orders/'+str(order['id'])+'/'
api(path+'weigh',dict(items=[dict(itemId=order['items'][0]['id'],actualWeightGrams=1080)]))
api(path+'ready',{})
wait_text(123,'540')
assert not any('540' in row['body']['text'] and row['target']==str(group) for row in fixture())
api(prefix+'ready',{})
api(path+'deliver',{})
api(prefix+'complete',{})
print('Group production and private final amount OK',flush=True)
second=api('products',dict(name='Test B',pricePerPiece=140,estimatedUnitWeightGrams=300))['id']
api('recipes',dict(productId=second,name='Test B',yieldGrams=1000,items=[dict(ingredientId=ingredient,quantity=600,unit='G')]))
new_pool=api('order-pools',dict(name='Cart',products=[dict(productId=product),dict(productId=second)]))['id']
other=f'order-pools/{new_pool}/'
api(other+'open',{})
buyer=712
private(buyer,'Заказ: 500 г test')
assert api(other+'orders')['total']==0
private(buyer,'/start')
for label in ['Каталог','Test','В корзину','Каталог','Test B','В корзину']:
    click(label,buyer,buyer)
wait_text(buyer,'265')
compose('restart','sausage-maxbot')
for attempt in range(35):
    try:
        if request(hook_url+'/health/ready')['outbox']:break
    except (OSError,RuntimeError):pass
    time.sleep(1)
else:raise RuntimeError('Bot restart failed')
private(buyer,'/cart')
wait_text(buyer,'265')
click('Оформить заказ',buyer,buyer)
click('Подтвердить',buyer,buyer)
contacts(buyer)
placed=api(other+'orders')
assert placed['total']==1 and placed['items'][0]['estimatedTotal']==265 and placed['items'][0]['status']=='PendingReview'
private(buyer,'/orders')
wait_text(buyer,'На рассмотрении')
approve(placed['items'][0])
wait_text(buyer,f"Заказ №{placed['items'][0]['id']} принят")
private(buyer,'/orders')
wait_text(buyer,'Заказ принят')
print('Private cart with two products, restart and history OK',flush=True)
def buy(uid):
    private(uid,'Заказ: 1 test')
    click('Подтвердить',uid,uid)
    contacts(uid)
with ThreadPoolExecutor(max_workers=4) as workers:
    list(workers.map(buy,range(801,809)))
assert api(other+'orders')['total']==9
assert sum(x['quantity'] for x in api(other+'production-plan'))==2
waiting=api(f'orders?poolId={new_pool}&status=PendingReview')
assert waiting['total']==8
for record in waiting['items']:
    approve(record)
assert sum(x['quantity'] for x in api(other+'production-plan'))==10
accounts=set()
for record in api(other+'orders')['items']:
    profile=api('customers/'+str(record['customerId']))
    uid=profile['maxUserId']
    assert profile['id']==record['customerId'] and record['createdAt'] and record['confirmedAt']
    assert profile['phoneNumber']==record['recipientPhone']==f'+79000000{uid:03d}'
    assert profile['deliveryAddress']==record['deliveryAddress']==f'Сызрань, Тестовая {uid}'
    assert profile['firstName']==record['recipientFirstName']=='Иван'
    assert profile['lastName']==record['recipientLastName']=='Тестов'
    assert all(line['quantity']==1 and line['weightGrams']==0 for line in record['items'])
    accounts.add(uid)
assert accounts=={buyer,*range(801,809)}
print('9 distinct MAX accounts, recipient snapshots and quantities OK',flush=True)
api(other+'close',{})
private(buyer,'Заказ: 1 test')
assert api(other+'orders')['total']==9
print('Concurrent orders and confirmations 8/8 OK',flush=True)

def verify_private_batch():
    # One shared phone must not merge two MAX profiles or reveal the other address.
    product_id = price['Сервелат']['id']
    recipe = next(r for r in drafts if r['productId'] == product_id)
    api(f"recipes/{recipe['id']}/copy?targetProductId={product_id}", {})
    batch = api('order-pools', dict(name='Учебная партия', products=[dict(productId=product_id)]))
    path = f"order-pools/{batch['id']}/"
    api(path+'open', {})
    phone = '+79000000011'
    for uid, quantity in [(901, 2), (902, 3)]:
        private(uid, f'Заказ: {quantity} шт. сервелат')
        click('Подтвердить', uid, uid)
        for value in ['Анна', 'Примерова', phone, f'Сызрань, Учебная {uid}']:
            private(uid, value)
        event = click('Подтвердить заказ', uid, uid)
        request(url, event, headers)
        wait_text(uid, 'На рассмотрении')
    orders = api(path+'orders')
    assert orders['total'] == 2 and not api(path+'shopping-list')
    by_user = {}
    for order in orders['items']:
        profile = api(f"customers/{order['customerId']}")
        uid = profile['maxUserId']
        assert profile['phoneNumber'] == order['recipientPhone'] == phone
        assert profile['deliveryAddress'] == order['deliveryAddress'] == f'Сызрань, Учебная {uid}'
        assert order['status'] == 'PendingReview'
        by_user[uid] = order
    accepted, rejected = by_user[901], by_user[902]
    assert accepted['estimatedTotal'] == 640 and rejected['estimatedTotal'] == 960
    assert accepted['items'][0]['quantity'] == 2
    assert accepted['items'][0]['estimatedWeightGrams'] == 1000
    approve(accepted)
    wait_text(901, f"Заказ №{accepted['id']} принят")
    key = f"orders/{accepted['id']}/"
    api(key+'review', dict(approve=True, updatedAt=accepted['updatedAt']), 409)
    api(path+'close', {}, 409)
    decision = api(f"orders/{rejected['id']}/review", dict(
        approve=False, updatedAt=rejected['updatedAt'], reason='Нет свободных мест'))
    assert decision['status'] == 'Rejected'
    wait_text(902, 'Нет свободных мест')
    plan = api(path+'production-plan')
    assert len(plan) == 1 and plan[0]['quantity'] == 2 and plan[0]['estimatedWeightGrams'] == 1000
    api(path+'close', {})
    needs = api(path+'shopping-list')
    meat = next(n for n in needs if n['name']=='Мясо')
    assert meat['unit'] == 'Kg' and meat['quantity'] == 1
    api(path+'purchasing', {})
    for need in needs:
        api(path+f"shopping-list/{need['id']}?purchased=true", method='PUT')
    assert all(n['purchased'] for n in api(path+'shopping-list'))
    api(path+'start-production', {})
    api(key+'ready', {}, 409)
    api(key+'delivery', dict(city='Сызрань', fee=100), method='PUT')
    weighed = api(key+'weigh', dict(items=[
        dict(itemId=accepted['items'][0]['id'], actualWeightGrams=960)]))
    assert weighed['finalTotal'] == 614.40 and weighed['amountDue'] == 714.40
    api(key+'ready', {})
    wait_text(901, '714,40 ₽')
    for row in fixture():
        target = row['target']
        text = row['body']['text']
        for uid in (901, 902):
            if target != str(uid):
                assert f'Учебная {uid}' not in text
        if target != '901':
            assert '714,40 ₽' not in text
        if target != '902':
            assert 'Нет свободных мест' not in text
    api(path+'ready', {})
    assert api(key+'deliver', {})['status']=='Delivered'
    assert api(path+'complete', {})['status']=='Completed'
    print(f"Batch #{batch['id']} OK. Order #{accepted['id']}: 2 pcs, 1000g, 640 RUB; "
          f"960g, 614.40 + 100 = 714.40 RUB. Order #{rejected['id']}: rejected. "
          "Same phone, separate buyers, private receipts, 1kg meat.", flush=True)

verify_private_batch()
restored = restore_snapshot()
assert restored['delivered'] == 2 and restored['rejected'] == 1
assert restored['deliveredGoods'] == 1154.40 and restored['deliveredFees'] == 100
for attempt in range(25):
    state=request(hook_url+'/health/ready')
    if not state['inFlight'] and state['lastSent'] and not api('notifications/failed'):break
    time.sleep(.25)
else:raise RuntimeError('Outbox not healthy')
for tick in range(int(os.getenv('SHOP_SOAK_SECONDS','0'))):
    private(buyer,'/menu')
    assert request(hook_url+'/health/ready')['outbox']
    time.sleep(1)
logs=compose('logs','--no-color','sausage-maxbot')
for name in ['bot','callback','webhook','owner','totp']:
    assert secret(name).encode() not in logs
assert 'Заказ: 1 test'.encode() not in logs
print('Bot readiness and log privacy OK',flush=True)
new='Aa5!'+secrets.token_hex(24)
compose('run','--rm','--no-deps','-T','sausage-migrate','--recover-owner',data=(new+'\n').encode())
api('auth/me',expect=401)
while otp()==code:time.sleep(1)
request(login,{**account,'password':new,'code':otp()})
print('Password recovery, MFA, session revocation OK')
