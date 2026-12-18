"""Preserve legacy visibility while supporting separate sibling profiles."""

import sqlalchemy as sa
from alembic import op

revision = "20261218_0007"
down_revision = "20261120_0006"
branch_labels = None
depends_on = None


def upgrade() -> None:
    for name in ("is_preemie", "is_additional"):
        op.add_column("children", sa.Column(name, sa.Boolean(), nullable=False, server_default=sa.false()))


def downgrade() -> None:
    op.drop_column("children", "is_additional")
    op.drop_column("children", "is_preemie")
