from fastapi.testclient import TestClient
from app.main import app


def test_public_policy_navigation():
    client = TestClient(app)
    paths = ['/privacy', '/delete-account', '/community-rules', '/cookies', '/terms']
    for path in paths:
        response = client.get(path)
        assert response.status_code == 200
        assert 'viewport' in response.text and 'support@senshilabs.com.tr' in response.text
        assert 'set-cookie' not in response.headers and '<script' not in response.text
        for link in paths:
            assert f'href="{link}"' in response.text
    assert '?subject=OkeyX' in client.get('/delete-account').text
