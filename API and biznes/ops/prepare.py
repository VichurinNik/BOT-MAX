"""Локальная инициализация. Существующий каталог никогда не перезаписывается."""
import base64, datetime, ipaddress, os, secrets, subprocess
from pathlib import Path
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

root = Path(os.environ["SHOP_HOME"]).resolve()
if root.is_relative_to(Path(__file__).resolve().parents[1]):
    raise SystemExit("Храните секреты вне проекта")
os.umask(0o077)
root.mkdir(mode=0o700,parents=True,exist_ok=False)
if os.name == 'nt':
    current = subprocess.check_output(['whoami','/user','/fo','csv','/nh'],encoding='utf-8',errors='replace').strip().split(',')[-1].strip('"')
    subprocess.run(['icacls',str(root),'/inheritance:r','/grant:r','*'+current+':(OI)(CI)F'],check=True,stdout=subprocess.DEVNULL)
(root/'backups').mkdir()
(root/'alerts').mkdir()
def save(name,data):
    with (root/name).open('xb') as f:
        f.write(data if isinstance(data,bytes) else data.encode())
for name in ['runtime','backup','postgres','bot','callback','webhook','protection-pass']:
    save(name,secrets.token_hex(32))
save('max-token','')
save('owner','Aa3!'+secrets.token_urlsafe(27))
save('totp',base64.b32encode(secrets.token_bytes(20)))
keypair=subprocess.check_output(['docker','run','--rm','--network','none','--log-driver','none','shop-ops-local','age-keygen'],stderr=subprocess.DEVNULL).decode()
save('restore.agekey',keypair)
save('recipient',next(s.split(': ',1)[1] for s in keypair.splitlines() if s.startswith('# public key:')))
def certificate(name,days,tls=False):
    key=rsa.generate_private_key(public_exponent=65537,key_size=3072)
    subject=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,name)])
    now=datetime.datetime.now(datetime.timezone.utc)
    cert=x509.CertificateBuilder().subject_name(subject).issuer_name(subject).public_key(key.public_key()).serial_number(x509.random_serial_number()).not_valid_before(now-datetime.timedelta(minutes=5)).not_valid_after(now+datetime.timedelta(days=days))
    if tls:
        cert=cert.add_extension(x509.SubjectAlternativeName([x509.DNSName('localhost'),x509.IPAddress(ipaddress.ip_address('127.0.0.1'))]),critical=False)
        cert=cert.add_extension(x509.ExtendedKeyUsage([x509.ExtendedKeyUsageOID.SERVER_AUTH]),critical=False)
    return key,cert.sign(key, hashes.SHA256())
key,cert=certificate('localhost',90,True)
save('tls.crt',cert.public_bytes(ser.Encoding.PEM))
save('tls.key',key.private_bytes(ser.Encoding.PEM,ser.PrivateFormat.PKCS8,ser.NoEncryption()))
key,cert=certificate('SausageShop Data Protection',1095)
save('protection.pfx',pkcs12.serialize_key_and_certificates(b'shop',key,cert,None,ser.BestAvailableEncryption((root/'protection-pass').read_bytes())))
print('Подготовлены отдельные секреты и сертификат localhost. Ключи не выведены.')

