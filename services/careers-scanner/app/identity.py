"""The identity of this service, as a Google-signed token from the Cloud Run metadata server.

The service runs as one dedicated service account. The platform signs a short-lived identity token for it on request:
no key file, no secret and no credential of any kind exists in this container, in the image or in its configuration.
The token is valid only for the audience named here (the backend endpoint) and is never logged. Standard library only."""
import base64, http.client, json, re, time
from urllib.parse import quote

PATH = '/computeMetadata/v1/instance/service-accounts/default/identity'
TOKEN = re.compile(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$')
MAX_TOKEN_BYTES, REFRESH_BEFORE_EXPIRY_S = 4096, 300


class IdentityUnavailable(Exception):
    """Deliberately without detail: nothing from the metadata server's answer is passed on."""


class Identity:
    def __init__(self, audience: str, host: str = 'metadata.google.internal', timeout: float = 5):
        self.audience, self.host, self.timeout, self._cached = audience, host, timeout, None

    def token(self) -> str:
        now = time.time()
        if self._cached and self._cached[1] - now > REFRESH_BEFORE_EXPIRY_S: return self._cached[0]
        self._cached = None
        try:
            c = http.client.HTTPConnection(self.host, timeout=self.timeout)
            # format=full adds the service account's e-mail, which the backend requires beside the numeric subject.
            c.request('GET', f'{PATH}?audience={quote(self.audience, safe="")}&format=full', headers={'Metadata-Flavor': 'Google'})
            r = c.getresponse(); raw = r.read(MAX_TOKEN_BYTES + 1); flavor = r.getheader('Metadata-Flavor'); c.close()
            # Only the real metadata server answers with this header; anything else is not trusted as a token source.
            if r.status != 200 or flavor != 'Google' or len(raw) > MAX_TOKEN_BYTES: raise ValueError
            token = raw.decode('ascii').strip()
            if not TOKEN.match(token): raise ValueError
            part = token.split('.')[1]; claims = json.loads(base64.urlsafe_b64decode(part + '=' * (-len(part) % 4)))
            # Not a signature check (the backend does that): only that this is the token that was asked for.
            if claims.get('aud') != self.audience or not isinstance(claims.get('exp'), (int, float)) or claims['exp'] <= now + 60: raise ValueError
        except (OSError, http.client.HTTPException, ValueError, UnicodeError, AttributeError): raise IdentityUnavailable() from None
        self._cached = (token, float(claims['exp']))
        return token
