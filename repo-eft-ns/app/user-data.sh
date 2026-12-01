#!/bin/bash
# User data de la plantilla de lanzamiento lt-web-ns (Amazon Linux 2023).
# Instala Apache + PHP, obtiene las credenciales de RDS desde Secrets Manager
# y publica el sitio "Proyecto Cloud NS".
set -euxo pipefail

REGION="us-east-1"
DB_ID="db-ns"
DB_NAME="appdb"
BUCKET="eft-static-ns"
S3_URL="https://${BUCKET}.s3.amazonaws.com"

dnf install -y httpd php php-mysqlnd jq

# Metadatos de la instancia (IMDSv2)
TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
IP=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)

# Endpoint de RDS y secreto administrado por RDS en Secrets Manager (rol LabInstanceProfile)
DB_HOST=$(aws rds describe-db-instances --region "$REGION" --db-instance-identifier "$DB_ID" \
  --query 'DBInstances[0].Endpoint.Address' --output text)
SECRET_ARN=$(aws rds describe-db-instances --region "$REGION" --db-instance-identifier "$DB_ID" \
  --query 'DBInstances[0].MasterUserSecret.SecretArn' --output text)
aws secretsmanager get-secret-value --region "$REGION" --secret-id "$SECRET_ARN" \
  --query SecretString --output text \
  | jq --arg host "$DB_HOST" --arg db "$DB_NAME" '{host:$host, db:$db, user:.username, pass:.password}' \
  > /var/www/db.json
chown root:apache /var/www/db.json
chmod 640 /var/www/db.json

jq -n --arg iid "$IID" --arg az "$AZ" --arg ip "$IP" --arg s3 "$S3_URL" \
  '{instancia:$iid, zona:$az, ip:$ip, s3:$s3}' > /var/www/meta.json
chmod 644 /var/www/meta.json

echo "OK" > /var/www/html/health.html

cat > /var/www/html/index.php <<'PHP'
<?php
$meta = json_decode(file_get_contents('/var/www/meta.json'), true);
$cfg  = json_decode(file_get_contents('/var/www/db.json'), true);
$e = fn($s) => htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');

$dbOk = false; $total = 0; $ultimas = []; $error = '';
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);
try {
    $db = new mysqli($cfg['host'], $cfg['user'], $cfg['pass'], $cfg['db']);
    $db->query("CREATE TABLE IF NOT EXISTS visitas (
        id INT AUTO_INCREMENT PRIMARY KEY,
        instancia VARCHAR(32) NOT NULL,
        zona VARCHAR(32) NOT NULL,
        fecha TIMESTAMP DEFAULT CURRENT_TIMESTAMP)");
    $st = $db->prepare("INSERT INTO visitas (instancia, zona) VALUES (?, ?)");
    $st->bind_param('ss', $meta['instancia'], $meta['zona']);
    $st->execute();
    $total = $db->query("SELECT COUNT(*) FROM visitas")->fetch_row()[0];
    $ultimas = $db->query("SELECT id, instancia, zona, fecha FROM visitas ORDER BY id DESC LIMIT 5")->fetch_all(MYSQLI_ASSOC);
    $dbOk = true;
} catch (Throwable $ex) {
    $error = 'No se pudo conectar a la base de datos';
}
?>
<!DOCTYPE html>
<html lang="es">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Proyecto Cloud NS</title>
  <link rel="stylesheet" href="<?= $e($meta['s3']) ?>/styles.css">
</head>
<body>
  <header>
    <img src="<?= $e($meta['s3']) ?>/logo-ns.png" alt="Logo NS">
    <div>
      <h1>Proyecto Cloud NS</h1>
      <p>Arquitectura de 3 capas en AWS · Soluciones Cloud (CCY0010)</p>
    </div>
  </header>
  <main>
    <section class="card">
      <h2>Capa web (EC2 + Auto Scaling + ALB)</h2>
      <p>Esta respuesta la entregó:</p>
      <table>
        <tr><td>Instancia EC2</td><td><b><?= $e($meta['instancia']) ?></b></td></tr>
        <tr><td>Zona de disponibilidad</td><td><b><?= $e($meta['zona']) ?></b></td></tr>
        <tr><td>IP privada</td><td><?= $e($meta['ip']) ?></td></tr>
      </table>
      <p class="nota">Recarga la página: el Application Load Balancer reparte las visitas entre las instancias de ambas zonas.</p>
    </section>
    <section class="card">
      <h2>Capa de datos (RDS MySQL Multi-AZ)</h2>
      <?php if ($dbOk): ?>
        <p class="ok">Conectado a <b>db-ns</b></p>
        <p>Visitas registradas en la base de datos: <span class="contador"><?= $e($total) ?></span></p>
        <table>
          <tr><th>#</th><th>Instancia</th><th>Zona</th><th>Fecha (UTC)</th></tr>
          <?php foreach ($ultimas as $v): ?>
          <tr><td><?= $e($v['id']) ?></td><td><?= $e($v['instancia']) ?></td><td><?= $e($v['zona']) ?></td><td><?= $e($v['fecha']) ?></td></tr>
          <?php endforeach; ?>
        </table>
      <?php else: ?>
        <p class="error"><?= $e($error) ?></p>
      <?php endif; ?>
    </section>
    <section class="card">
      <h2>Capa de almacenamiento (Amazon S3)</h2>
      <p>El logo y la hoja de estilos se cargan desde el bucket <b>eft-static-ns</b>.</p>
    </section>
  </main>
  <footer>NS · Evaluación Final Transversal · AWS Academy Learner Lab</footer>
</body>
</html>
PHP
rm -f /var/www/html/index.html

systemctl enable --now httpd
