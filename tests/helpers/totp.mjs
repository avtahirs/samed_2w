import {createHmac} from 'node:crypto'
export function totp(secret,seconds=Math.floor(Date.now()/1000)) {
 const alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';let bits=''
 for(const c of secret.toUpperCase().replace(/=+$/,'')){const i=alphabet.indexOf(c);if(i<0)throw Error('Invalid base32 secret');bits+=i.toString(2).padStart(5,'0')}
 const bytes=[];for(let i=0;i+8<=bits.length;i+=8)bytes.push(parseInt(bits.slice(i,i+8),2))
 const counter=Buffer.alloc(8);counter.writeBigUInt64BE(BigInt(Math.floor(seconds/30)))
 const hash=createHmac('sha1',Buffer.from(bytes)).update(counter).digest(),offset=hash[hash.length-1]&15
 return String((hash.readUInt32BE(offset)&0x7fffffff)%1000000).padStart(6,'0')
}
