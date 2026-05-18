type Env = {
  FIREBASE_PROJECT_ID: string;
  GOOGLE_CLIENT_ID: string;
  GOOGLE_CLIENT_SECRET: string;
  GOOGLE_DRIVE_FOLDER_ID: string;
  GOOGLE_DRIVE_FOLDER_IDS?: string;
  GOOGLE_REFRESH_TOKEN: string;
};

type FirebaseJwk = JsonWebKey & {
  kid: string;
};

type FirebaseJwks = {
  keys: FirebaseJwk[];
};

const jsonResponse = (body: unknown, init?: ResponseInit) => {
  return new Response(JSON.stringify(body), {
    ...init,
    headers: {
      'content-type': 'application/json',
      'access-control-allow-origin': '*',
      'access-control-allow-methods': 'GET,POST,OPTIONS',
      'access-control-allow-headers': 'authorization,content-type',
      ...init?.headers,
    },
  });
};

const corsHeaders = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET,POST,OPTIONS',
  'access-control-allow-headers': 'authorization,content-type',
};

const base64UrlDecode = (value: string) => {
  const base64 = value.replace(/-/g, '+').replace(/_/g, '/');
  const padded = base64.padEnd(base64.length + ((4 - (base64.length % 4)) % 4), '=');

  return Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
};

const decodeJwtPart = <T>(value: string): T => {
  return JSON.parse(new TextDecoder().decode(base64UrlDecode(value))) as T;
};

const verifyFirebaseToken = async (request: Request, env: Env) => {
  const authorization = request.headers.get('authorization');
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length)
    : '';

  if (!token) throw new Error('missing_token');

  const [headerPart, payloadPart, signaturePart] = token.split('.');
  if (!headerPart || !payloadPart || !signaturePart) {
    throw new Error('invalid_token');
  }

  const header = decodeJwtPart<{ alg: string; kid: string }>(headerPart);
  const payload = decodeJwtPart<{
    aud: string;
    exp: number;
    iss: string;
    sub: string;
  }>(payloadPart);

  if (header.alg !== 'RS256') throw new Error('invalid_token_alg');
  if (payload.aud !== env.FIREBASE_PROJECT_ID) throw new Error('invalid_token_aud');
  if (payload.iss !== `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`) {
    throw new Error('invalid_token_iss');
  }
  if (payload.exp * 1000 < Date.now()) throw new Error('expired_token');

  const jwksResponse = await fetch(
    'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'
  );
  const jwks = (await jwksResponse.json()) as FirebaseJwks;
  const jwk = jwks.keys.find((key) => key.kid === header.kid);
  if (!jwk) throw new Error('unknown_token_key');

  const publicKey = await crypto.subtle.importKey(
    'jwk',
    jwk,
    {
      name: 'RSASSA-PKCS1-v1_5',
      hash: 'SHA-256',
    },
    false,
    ['verify']
  );
  const valid = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    publicKey,
    base64UrlDecode(signaturePart),
    new TextEncoder().encode(`${headerPart}.${payloadPart}`)
  );

  if (!valid) throw new Error('invalid_token_signature');

  return {
    uid: payload.sub,
  };
};

const getGoogleAccessToken = async (env: Env) => {
  const tokenResponse = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: {
      'content-type': 'application/x-www-form-urlencoded',
    },
    body: new URLSearchParams({
      client_id: env.GOOGLE_CLIENT_ID,
      client_secret: env.GOOGLE_CLIENT_SECRET,
      grant_type: 'refresh_token',
      refresh_token: env.GOOGLE_REFRESH_TOKEN,
    }),
  });

  if (!tokenResponse.ok) {
    const errorText = await tokenResponse.text();

    throw new Error(`google_token_failed_${tokenResponse.status}_${errorText}`);
  }

  const tokenData = (await tokenResponse.json()) as { access_token: string };

  return tokenData.access_token;
};

const parseDriveFolderTargets = (rawTargets: string | undefined) => {
  if (!rawTargets?.trim()) return {};

  try {
    const parsed = JSON.parse(rawTargets) as unknown;

    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('invalid_drive_folder_targets');
    }

    return Object.fromEntries(
      Object.entries(parsed).map(([key, value]) => {
        if (typeof value !== 'string' || !value.trim()) {
          throw new Error('invalid_drive_folder_targets');
        }

        return [key, value.trim()];
      })
    );
  } catch (error) {
    if (error instanceof Error && error.message === 'invalid_drive_folder_targets') {
      throw error;
    }

    throw new Error('invalid_drive_folder_targets_json');
  }
};

const resolveDriveRootFolderId = ({
  env,
  target,
}: {
  env: Env;
  target?: string;
}) => {
  const normalizedTarget = target?.trim() ?? '';

  if (!normalizedTarget || normalizedTarget === 'default') {
    return env.GOOGLE_DRIVE_FOLDER_ID;
  }

  if (!/^[A-Za-z0-9_-]{1,64}$/.test(normalizedTarget)) {
    throw new Error('invalid_drive_folder_target');
  }

  const targets = parseDriveFolderTargets(env.GOOGLE_DRIVE_FOLDER_IDS);
  const folderId = targets[normalizedTarget];

  if (!folderId) {
    throw new Error('unknown_drive_folder_target');
  }

  return folderId;
};

const escapeDriveQueryValue = (value: string) => {
  return value.replace(/\\/g, '\\\\').replace(/'/g, "\\'");
};

const getOrCreateDriveFolder = async ({
  accessToken,
  name,
  parentFolderId,
}: {
  accessToken: string;
  name: string;
  parentFolderId: string;
}) => {
  const query = [
    "mimeType = 'application/vnd.google-apps.folder'",
    `name = '${escapeDriveQueryValue(name)}'`,
    `'${parentFolderId}' in parents`,
    'trashed = false',
  ].join(' and ');
  const searchResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files?q=${encodeURIComponent(query)}&fields=files(id,name)&pageSize=1`,
    {
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    }
  );

  if (!searchResponse.ok) {
    const errorText = await searchResponse.text();

    throw new Error(`drive_folder_search_failed_${searchResponse.status}_${errorText}`);
  }

  const searchData = (await searchResponse.json()) as {
    files: Array<{ id: string; name: string }>;
  };

  if (searchData.files[0]) {
    return searchData.files[0].id;
  }

  const createResponse = await fetch(
    'https://www.googleapis.com/drive/v3/files?fields=id,name',
    {
      method: 'POST',
      headers: {
        authorization: `Bearer ${accessToken}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        mimeType: 'application/vnd.google-apps.folder',
        name,
        parents: [parentFolderId],
      }),
    }
  );

  if (!createResponse.ok) {
    const errorText = await createResponse.text();

    throw new Error(`drive_folder_create_failed_${createResponse.status}_${errorText}`);
  }

  const createData = (await createResponse.json()) as { id: string; name: string };

  return createData.id;
};

const findDriveFolderByName = async ({
  accessToken,
  name,
  parentFolderId,
}: {
  accessToken: string;
  name: string;
  parentFolderId: string;
}) => {
  const query = [
    "mimeType = 'application/vnd.google-apps.folder'",
    `name = '${escapeDriveQueryValue(name)}'`,
    `'${parentFolderId}' in parents`,
    'trashed = false',
  ].join(' and ');
  const searchResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files?q=${encodeURIComponent(query)}&fields=files(id,name)&pageSize=1`,
    {
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    }
  );

  if (!searchResponse.ok) {
    const errorText = await searchResponse.text();

    throw new Error(`drive_folder_search_failed_${searchResponse.status}_${errorText}`);
  }

  const searchData = (await searchResponse.json()) as {
    files: Array<{ id: string; name: string }>;
  };

  return searchData.files[0] ?? null;
};

const findDriveFileByName = async ({
  accessToken,
  folderId,
  name,
}: {
  accessToken: string;
  folderId: string;
  name: string;
}) => {
  const query = [
    `name = '${escapeDriveQueryValue(name)}'`,
    `'${folderId}' in parents`,
    'trashed = false',
  ].join(' and ');
  const searchResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files?q=${encodeURIComponent(query)}&fields=files(id,name,webViewLink,webContentLink)&pageSize=1`,
    {
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    }
  );

  if (!searchResponse.ok) {
    const errorText = await searchResponse.text();

    throw new Error(`drive_file_search_failed_${searchResponse.status}_${errorText}`);
  }

  const searchData = (await searchResponse.json()) as {
    files: Array<{
      id: string;
      name: string;
      webContentLink?: string;
      webViewLink?: string;
    }>;
  };

  return searchData.files[0] ?? null;
};

const splitFileName = (fileName: string) => {
  const dotIndex = fileName.lastIndexOf('.');

  if (dotIndex <= 0 || dotIndex === fileName.length - 1) {
    return {
      baseName: fileName,
      extension: '',
    };
  }

  return {
    baseName: fileName.slice(0, dotIndex),
    extension: fileName.slice(dotIndex),
  };
};

const getAvailableDriveFileName = async ({
  accessToken,
  folderId,
  originalName,
  userId,
}: {
  accessToken: string;
  folderId: string;
  originalName: string;
  userId: string;
}) => {
  const originalFile = await findDriveFileByName({
    accessToken,
    folderId,
    name: originalName,
  });

  if (!originalFile) return originalName;

  const { baseName, extension } = splitFileName(originalName);
  const userSuffix = userId.slice(0, 8) || 'usuario';
  let index = 1;

  while (index <= 100) {
    const candidateName =
      index === 1
        ? `${baseName}-${userSuffix}${extension}`
        : `${baseName}-${userSuffix}-${index}${extension}`;
    const existingFile = await findDriveFileByName({
      accessToken,
      folderId,
      name: candidateName,
    });

    if (!existingFile) return candidateName;

    index += 1;
  }

  return `${baseName}-${userSuffix}-${crypto.randomUUID()}${extension}`;
};

const uploadFileToDrive = async ({
  accessToken,
  file,
  folderId,
  name,
}: {
  accessToken: string;
  file: File;
  folderId: string;
  name: string;
}) => {
  const boundary = `db-foto-${crypto.randomUUID()}`;
  const metadata = {
    name,
    parents: [folderId],
  };
  const body = new Blob(
    [
      `--${boundary}\r\n`,
      'Content-Type: application/json; charset=UTF-8\r\n\r\n',
      JSON.stringify(metadata),
      '\r\n',
      `--${boundary}\r\n`,
      `Content-Type: ${file.type || 'image/jpeg'}\r\n\r\n`,
      file,
      '\r\n',
      `--${boundary}--`,
    ],
    { type: `multipart/related; boundary=${boundary}` }
  );
  const uploadResponse = await fetch(
    'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,name,webViewLink,webContentLink',
    {
      method: 'POST',
      headers: {
        authorization: `Bearer ${accessToken}`,
        'content-type': `multipart/related; boundary=${boundary}`,
      },
      body,
    }
  );

  if (!uploadResponse.ok) {
    const errorText = await uploadResponse.text();

    throw new Error(`drive_upload_failed_${uploadResponse.status}_${errorText}`);
  }

  return (await uploadResponse.json()) as {
    id: string;
    name: string;
    webContentLink?: string;
    webViewLink?: string;
  };
};

const makeDriveFileReadableByLink = async ({
  accessToken,
  fileId,
}: {
  accessToken: string;
  fileId: string;
}) => {
  const permissionResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files/${fileId}/permissions`,
    {
      method: 'POST',
      headers: {
        authorization: `Bearer ${accessToken}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        role: 'reader',
        type: 'anyone',
      }),
    }
  );

  if (!permissionResponse.ok) {
    const errorText = await permissionResponse.text();

    throw new Error(
      `drive_permission_failed_${permissionResponse.status}_${errorText}`
    );
  }
};

const downloadDriveFile = async ({
  accessToken,
  fileId,
}: {
  accessToken: string;
  fileId: string;
}) => {
  const downloadResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files/${fileId}?alt=media`,
    {
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    }
  );

  if (!downloadResponse.ok) {
    const errorText = await downloadResponse.text();

    throw new Error(`drive_download_failed_${downloadResponse.status}_${errorText}`);
  }

  return downloadResponse;
};

const listDriveFolderChildren = async ({
  accessToken,
  folderId,
}: {
  accessToken: string;
  folderId: string;
}) => {
  const files: Array<{ id: string; name: string }> = [];
  let pageToken = '';

  do {
    const query = [`'${folderId}' in parents`, 'trashed = false'].join(' and ');
    const searchUrl = new URL('https://www.googleapis.com/drive/v3/files');

    searchUrl.searchParams.set('q', query);
    searchUrl.searchParams.set('fields', 'nextPageToken,files(id,name)');
    searchUrl.searchParams.set('pageSize', '1000');
    if (pageToken) searchUrl.searchParams.set('pageToken', pageToken);

    const searchResponse = await fetch(searchUrl.toString(), {
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    });

    if (!searchResponse.ok) {
      const errorText = await searchResponse.text();

      throw new Error(`drive_folder_children_failed_${searchResponse.status}_${errorText}`);
    }

    const searchData = (await searchResponse.json()) as {
      files: Array<{ id: string; name: string }>;
      nextPageToken?: string;
    };

    files.push(...searchData.files);
    pageToken = searchData.nextPageToken ?? '';
  } while (pageToken);

  return files;
};

const crcTable = (() => {
  const table = new Uint32Array(256);
  for (let index = 0; index < table.length; index += 1) {
    let value = index;
    for (let bit = 0; bit < 8; bit += 1) {
      value = value & 1 ? 0xedb88320 ^ (value >>> 1) : value >>> 1;
    }
    table[index] = value >>> 0;
  }
  return table;
})();

const crc32 = (bytes: Uint8Array) => {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc = crcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
};

const writeUint16 = (buffer: number[], value: number) => {
  buffer.push(value & 0xff, (value >>> 8) & 0xff);
};

const writeUint32 = (buffer: number[], value: number) => {
  buffer.push(
    value & 0xff,
    (value >>> 8) & 0xff,
    (value >>> 16) & 0xff,
    (value >>> 24) & 0xff
  );
};

const appendBytes = (buffer: number[], bytes: Uint8Array) => {
  for (const byte of bytes) {
    buffer.push(byte);
  }
};

const appendNumbers = (buffer: number[], values: number[]) => {
  for (const value of values) {
    buffer.push(value);
  }
};

const safeZipPathPart = (value: string) => {
  const safe = value
    .trim()
    .replace(/[\\/:*?"<>|]+/g, '_')
    .replace(/\s+/g, '_')
    .replace(/^_+|_+$/g, '');
  return safe || 'archivo';
};

const buildStoredZip = (entries: Array<{ path: string; bytes: Uint8Array }>) => {
  const encoder = new TextEncoder();
  const output: number[] = [];
  const centralDirectory: number[] = [];
  let localHeaderOffset = 0;

  for (const entry of entries) {
    const nameBytes = encoder.encode(entry.path);
    const crc = crc32(entry.bytes);

    writeUint32(output, 0x04034b50);
    writeUint16(output, 20);
    writeUint16(output, 0x0800);
    writeUint16(output, 0);
    writeUint16(output, 0);
    writeUint16(output, 0);
    writeUint32(output, crc);
    writeUint32(output, entry.bytes.length);
    writeUint32(output, entry.bytes.length);
    writeUint16(output, nameBytes.length);
    writeUint16(output, 0);
    appendBytes(output, nameBytes);
    appendBytes(output, entry.bytes);

    writeUint32(centralDirectory, 0x02014b50);
    writeUint16(centralDirectory, 20);
    writeUint16(centralDirectory, 20);
    writeUint16(centralDirectory, 0x0800);
    writeUint16(centralDirectory, 0);
    writeUint16(centralDirectory, 0);
    writeUint16(centralDirectory, 0);
    writeUint32(centralDirectory, crc);
    writeUint32(centralDirectory, entry.bytes.length);
    writeUint32(centralDirectory, entry.bytes.length);
    writeUint16(centralDirectory, nameBytes.length);
    writeUint16(centralDirectory, 0);
    writeUint16(centralDirectory, 0);
    writeUint16(centralDirectory, 0);
    writeUint16(centralDirectory, 0);
    writeUint32(centralDirectory, 0);
    writeUint32(centralDirectory, localHeaderOffset);
    appendBytes(centralDirectory, nameBytes);

    localHeaderOffset += 30 + nameBytes.length + entry.bytes.length;
  }

  const centralDirectoryOffset = output.length;
  appendNumbers(output, centralDirectory);

  writeUint32(output, 0x06054b50);
  writeUint16(output, 0);
  writeUint16(output, 0);
  writeUint16(output, entries.length);
  writeUint16(output, entries.length);
  writeUint32(output, centralDirectory.length);
  writeUint32(output, centralDirectoryOffset);
  writeUint16(output, 0);

  return new Uint8Array(output);
};

const deleteDriveFile = async ({
  accessToken,
  fileId,
}: {
  accessToken: string;
  fileId: string;
}) => {
  const deleteResponse = await fetch(
    `https://www.googleapis.com/drive/v3/files/${fileId}`,
    {
      method: 'DELETE',
      headers: {
        authorization: `Bearer ${accessToken}`,
      },
    }
  );

  if (deleteResponse.status === 404) return;

  if (!deleteResponse.ok) {
    const errorText = await deleteResponse.text();

    throw new Error(`drive_delete_failed_${deleteResponse.status}_${errorText}`);
  }
};

const safeCachePart = (value: string) => {
  const normalized = value.trim().toLowerCase().replace(/[^a-z0-9_-]+/g, '-');
  return normalized.replace(/^-+|-+$/g, '') || 'unknown';
};

const cartographyCacheFileName = ({ zoom }: { zoom: string }) => {
  return `${safeCachePart(zoom)}.zip`;
};

const resolveCartographyCacheFolder = async ({
  accessToken,
  rootFolderId,
  municipalityId,
  layer,
  create,
}: {
  accessToken: string;
  rootFolderId: string;
  municipalityId: string;
  layer: string;
  create: boolean;
}) => {
  const folderNames = [
    'cartography-cache',
    safeCachePart(municipalityId),
    safeCachePart(layer),
  ];
  let parentFolderId = rootFolderId;

  for (const folderName of folderNames) {
    const folder = create
      ? { id: await getOrCreateDriveFolder({ accessToken, name: folderName, parentFolderId }) }
      : await findDriveFolderByName({ accessToken, name: folderName, parentFolderId });

    if (!folder) return null;
    parentFolderId = folder.id;
  }

  return parentFolderId;
};

const resolveCartographyMunicipalityFolder = async ({
  accessToken,
  rootFolderId,
  municipalityId,
}: {
  accessToken: string;
  rootFolderId: string;
  municipalityId: string;
}) => {
  const root = await findDriveFolderByName({
    accessToken,
    name: 'cartography-cache',
    parentFolderId: rootFolderId,
  });
  if (!root) return null;

  return findDriveFolderByName({
    accessToken,
    name: safeCachePart(municipalityId),
    parentFolderId: root.id,
  });
};

export default {
  async fetch(request: Request, env: Env) {
    if (request.method === 'OPTIONS') {
      return jsonResponse({});
    }

    const url = new URL(request.url);

    if (url.pathname === '/health') {
      return jsonResponse({ ok: true });
    }

    if (url.pathname === '/cartography-cache' && request.method === 'GET') {
      try {
        await verifyFirebaseToken(request, env);
        const municipalityId = url.searchParams.get('municipalityId') ?? '';
        const layer = url.searchParams.get('layer') ?? '';
        const zoom = url.searchParams.get('zoom') ?? '';

        if (!municipalityId || !layer || !zoom) {
          return jsonResponse({ error: 'missing_cartography_params' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);
        const rootFolderId = resolveDriveRootFolderId({ env });
        const folderId = await resolveCartographyCacheFolder({
          accessToken,
          rootFolderId,
          municipalityId,
          layer,
          create: false,
        });
        if (!folderId) {
          return jsonResponse({ error: 'cartography_cache_not_found' }, { status: 404 });
        }

        const driveFile = await findDriveFileByName({
          accessToken,
          folderId,
          name: cartographyCacheFileName({ zoom }),
        });
        if (!driveFile) {
          return jsonResponse({ error: 'cartography_cache_not_found' }, { status: 404 });
        }

        const driveResponse = await downloadDriveFile({
          accessToken,
          fileId: driveFile.id,
        });

        return new Response(driveResponse.body, {
          headers: {
            ...corsHeaders,
            'content-type':
              driveResponse.headers.get('content-type') || 'application/zip',
            'cache-control': 'private, max-age=3600',
          },
        });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'cartography_cache_download_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname === '/cartography-cache' && request.method === 'POST') {
      try {
        await verifyFirebaseToken(request, env);
        const formData = await request.formData();
        const file = formData.get('file');
        const municipalityId = String(formData.get('municipalityId') ?? '');
        const layer = String(formData.get('layer') ?? '');
        const zoom = String(formData.get('zoom') ?? '');

        if (!(file instanceof File) || !municipalityId || !layer || !zoom) {
          return jsonResponse({ error: 'invalid_cartography_cache_form' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);
        const rootFolderId = resolveDriveRootFolderId({ env });
        const folderId = await resolveCartographyCacheFolder({
          accessToken,
          rootFolderId,
          municipalityId,
          layer,
          create: true,
        });
        if (!folderId) {
          return jsonResponse({ error: 'cartography_cache_folder_failed' }, { status: 500 });
        }

        const name = cartographyCacheFileName({ zoom });
        const existingFile = await findDriveFileByName({
          accessToken,
          folderId,
          name,
        });
        if (existingFile) {
          await deleteDriveFile({ accessToken, fileId: existingFile.id });
        }
        const driveFile = await uploadFileToDrive({
          accessToken,
          file,
          folderId,
          name,
        });

        return jsonResponse({ driveFileId: driveFile.id, driveName: driveFile.name });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'cartography_cache_upload_failed',
          },
          { status: 500 }
        );
      }
    }

    if (
      url.pathname === '/delete-cartography-cache-municipio' &&
      request.method === 'POST'
    ) {
      try {
        await verifyFirebaseToken(request, env);
        const body = (await request.json().catch(() => ({}))) as {
          municipalityId?: string;
        };
        const municipalityId = body.municipalityId ?? '';
        if (!municipalityId) {
          return jsonResponse({ error: 'missing_municipality_id' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);
        const rootFolderId = resolveDriveRootFolderId({ env });
        const folder = await resolveCartographyMunicipalityFolder({
          accessToken,
          rootFolderId,
          municipalityId,
        });
        let deleted = 0;
        if (folder) {
          const children = await listDriveFolderChildren({
            accessToken,
            folderId: folder.id,
          });
          for (const child of children) {
            await deleteDriveFile({ accessToken, fileId: child.id });
            deleted += 1;
          }
          await deleteDriveFile({ accessToken, fileId: folder.id });
          deleted += 1;
        }

        return jsonResponse({ deleted });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'cartography_cache_delete_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname === '/delete-drive-municipio' && request.method === 'POST') {
      try {
        await verifyFirebaseToken(request, env);
        const body = (await request.json().catch(() => ({}))) as {
          fileIds?: string[];
          folderName?: string;
          folderTarget?: string;
        };
        const accessToken = await getGoogleAccessToken(env);
        const rootFolderId = resolveDriveRootFolderId({
          env,
          target: body.folderTarget,
        });
        const deletedFileIds = new Set<string>();
        let deletedFolderId = '';

        if (body.folderName) {
          const folderId = await findDriveFolderByName({
            accessToken,
            parentFolderId: rootFolderId,
            name: body.folderName,
          });

          if (folderId) {
            const children = await listDriveFolderChildren({
              accessToken,
              folderId: folderId.id,
            });

            for (const child of children) {
              await deleteDriveFile({ accessToken, fileId: child.id });
              deletedFileIds.add(child.id);
            }

            await deleteDriveFile({ accessToken, fileId: folderId.id });
            deletedFolderId = folderId.id;
          }
        }

        for (const fileId of body.fileIds ?? []) {
          if (deletedFileIds.has(fileId)) continue;

          await deleteDriveFile({ accessToken, fileId });
          deletedFileIds.add(fileId);
        }

        return jsonResponse({
          deletedFileIds: Array.from(deletedFileIds),
          deletedFolderId,
        });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'drive_delete_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname === '/drive-municipio-zip' && request.method === 'GET') {
      try {
        await verifyFirebaseToken(request, env);
        const folderName = url.searchParams.get('folderName') ?? '';
        const folderTarget = url.searchParams.get('folderTarget') ?? '';

        if (!folderName) {
          return jsonResponse({ error: 'missing_folder_name' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);
        const rootFolderId = resolveDriveRootFolderId({
          env,
          target: folderTarget,
        });
        const folder = await findDriveFolderByName({
          accessToken,
          parentFolderId: rootFolderId,
          name: folderName,
        });

        if (!folder) {
          return jsonResponse({ error: 'drive_folder_not_found' }, { status: 404 });
        }

        const children = (await listDriveFolderChildren({
          accessToken,
          folderId: folder.id,
        })).sort((a, b) => a.name.localeCompare(b.name));
        const entries: Array<{ path: string; bytes: Uint8Array }> = [];

        for (const child of children) {
          const driveResponse = await downloadDriveFile({
            accessToken,
            fileId: child.id,
          });
          entries.push({
            path: `fotos/${safeZipPathPart(folderName)}/${safeZipPathPart(child.name)}`,
            bytes: new Uint8Array(await driveResponse.arrayBuffer()),
          });
        }

        const zipBytes = buildStoredZip(entries);
        return new Response(zipBytes, {
          headers: {
            ...corsHeaders,
            'content-type': 'application/zip',
            'content-disposition': `attachment; filename="${safeZipPathPart(folderName)}.zip"`,
          },
        });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'drive_zip_download_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname === '/delete-drive-photo' && request.method === 'POST') {
      try {
        await verifyFirebaseToken(request, env);
        const body = (await request.json().catch(() => ({}))) as {
          fileId?: string;
        };

        if (!body.fileId) {
          return jsonResponse({ error: 'missing_file_id' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);

        await deleteDriveFile({ accessToken, fileId: body.fileId });

        return jsonResponse({ deletedFileId: body.fileId });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'drive_delete_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname === '/drive-photo' && request.method === 'GET') {
      try {
        await verifyFirebaseToken(request, env);
        const fileId = url.searchParams.get('fileId') ?? '';

        if (!fileId) {
          return jsonResponse({ error: 'missing_file_id' }, { status: 400 });
        }

        const accessToken = await getGoogleAccessToken(env);
        const driveResponse = await downloadDriveFile({ accessToken, fileId });

        return new Response(driveResponse.body, {
          headers: {
            ...corsHeaders,
            'content-type':
              driveResponse.headers.get('content-type') || 'application/octet-stream',
          },
        });
      } catch (error) {
        return jsonResponse(
          {
            error: error instanceof Error ? error.message : 'download_failed',
          },
          { status: 500 }
        );
      }
    }

    if (url.pathname !== '/upload-photo' || request.method !== 'POST') {
      return jsonResponse({ error: 'not_found' }, { status: 404 });
    }

    try {
      const user = await verifyFirebaseToken(request, env);
      const formData = await request.formData();
      const file = formData.get('file');
      const municipioId = String(formData.get('municipioId') ?? '');
      const municipioName = String(formData.get('municipioName') ?? '');
      const photoId = String(formData.get('photoId') ?? '');
      const refcat = String(formData.get('refcat') ?? '');
      const folderTarget = String(formData.get('folderTarget') ?? '');

      if (!(file instanceof File) || !municipioId || !municipioName || !photoId || !refcat) {
        return jsonResponse({ error: 'invalid_form' }, { status: 400 });
      }

      const accessToken = await getGoogleAccessToken(env);
      const rootFolderId = resolveDriveRootFolderId({
        env,
        target: folderTarget,
      });
      const municipioFolderId = await getOrCreateDriveFolder({
        accessToken,
        name: municipioName,
        parentFolderId: rootFolderId,
      });
      const driveFileName = await getAvailableDriveFileName({
        accessToken,
        folderId: municipioFolderId,
        originalName: file.name || `${refcat}_${photoId}.jpg`,
        userId: user.uid,
      });
      const driveFile = await uploadFileToDrive({
        accessToken,
        file,
        folderId: municipioFolderId,
        name: driveFileName,
      });
      await makeDriveFileReadableByLink({
        accessToken,
        fileId: driveFile.id,
      });

      return jsonResponse({
        createdBy: user.uid,
        driveFileId: driveFile.id,
        driveName: driveFile.name,
        webContentLink: driveFile.webContentLink ?? '',
        webViewLink: driveFile.webViewLink ?? '',
      });
    } catch (error) {
      return jsonResponse(
        {
          error: error instanceof Error ? error.message : 'upload_failed',
        },
        { status: 500 }
      );
    }
  },
};
