"""SMB2 server of the test lab: impacket on 127.0.0.1, share "media".

Clients come through labd's gate on 18445; this listens on 18446.
Usage: smbserver.py <media folder>
"""
import logging
import sys

from impacket import smb3structs as smb2
from impacket import smbserver
from impacket.ntlm import compute_lmhash, compute_nthash
from impacket.nt_errors import STATUS_SUCCESS

HOST, PORT = "127.0.0.1", 18446  # never another address: the Mac may be on a public network
USER, PASSWORD = "test", "test123"


def logoff(conn_id, server, packet):
    # impacket answers with session 0, which strict clients (go-smb2) drop
    # and wait for ever: keep the session's number, the client hangs up next.
    return [smb2.SMB2Logoff_Response()], None, STATUS_SUCCESS


def read(conn_id, server, packet):
    # At the end of a file impacket sends a read answer with an error code;
    # the protocol wants an error body there.
    commands, packets, code = plain_read(conn_id, server, packet)
    if code != STATUS_SUCCESS:
        commands = [smb2.SMB2Error()]
    return commands, packets, code


server = smbserver.SimpleSMBServer(listenAddress=HOST, listenPort=PORT)
server.addShare("media", sys.argv[1], "test library")
server.setSMB2Support(True)
server.addCredential(USER, 0, compute_lmhash(PASSWORD), compute_nthash(PASSWORD))
server.setSMBChallenge("")
server.setLogFile("")
server.getServer().hookSmb2Command(smb2.SMB2_LOGOFF, logoff)
plain_read = server.getServer().hookSmb2Command(smb2.SMB2_READ, read)
server.getServer().daemon_threads = True
logging.disable(logging.INFO)  # a line per read otherwise
server.start()
