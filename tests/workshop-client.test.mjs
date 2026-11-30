import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { workshopRequest } from '../lib/workshop-client.mjs';
test('native preview images upload with their declared MIME type and exact bytes', async () => {
  const bytes=Buffer.from([137,80,78,71,13,10,26,10]);
  const server=http.createServer((request,response)=>{
    const parts=[];request.on('data',part=>parts.push(part));request.on('end',()=>{
      assert.equal(request.headers['content-type'],'image/png');
      assert.deepEqual(Buffer.concat(parts),bytes);
      response.writeHead(200,{'Content-Type':'application/json'});response.end(JSON.stringify({accepted:true}));
    });
  });
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  try {
    const result=await workshopRequest(`http://127.0.0.1:${server.address().port}`,'/images',{method:'POST',bytes,contentType:'image/png'});
    assert.equal(result.accepted,true);
  } finally { await new Promise(resolve=>server.close(resolve)); }
});
