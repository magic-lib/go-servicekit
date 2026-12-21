package model

import (
	"regexp"
	"testing"

	"github.com/DATA-DOG/go-sqlmock"
	"github.com/stretchr/testify/assert"
	"github.com/zeromicro/go-zero/core/stores/sqlx"
)

func TestFindColumnsQueryIndexOncePerTable(t *testing.T) {
	db, mock, err := sqlmock.New()
	assert.NoError(t, err)
	defer db.Close()

	mock.ExpectQuery(regexp.QuoteMeta("from COLUMNS c")).WithArgs("db", "user").
		WillReturnRows(sqlmock.NewRows([]string{"COLUMN_NAME", "DATA_TYPE", "COLUMN_TYPE", "EXTRA", "COLUMN_COMMENT", "COLUMN_DEFAULT", "IS_NULLABLE", "ORDINAL_POSITION"}).
			AddRow("id", "bigint", "bigint", "auto_increment", "", nil, "NO", 1).
			AddRow("Name", "varchar", "varchar(64)", "", "", "", "NO", 2).
			AddRow("mobile", "varchar", "varchar(20)", "", "", "", "NO", 3).
			AddRow("remark", "varchar", "varchar(255)", "", "", "", "YES", 4))
	// 整张表只查一次索引；name 大小写与 COLUMNS 不同也要能匹配上
	mock.ExpectQuery(regexp.QuoteMeta("from  STATISTICS s")).WithArgs("db", "user").
		WillReturnRows(sqlmock.NewRows([]string{"COLUMN_NAME", "INDEX_NAME", "NON_UNIQUE", "SEQ_IN_INDEX"}).
			AddRow("id", "PRIMARY", 0, 1).
			AddRow("name", "uk_name_mobile", 0, 1).
			AddRow("mobile", "uk_name_mobile", 0, 2).
			AddRow("mobile", "idx_mobile", 1, 1))

	m := NewInformationSchemaModel(sqlx.NewSqlConnFromDB(db))
	data, err := m.FindColumns("db", "user")
	assert.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())

	got := map[string][]string{}
	for _, c := range data.Columns {
		if c.Index == nil {
			got[c.Name] = append(got[c.Name], "")
			continue
		}
		got[c.Name] = append(got[c.Name], c.Index.IndexName)
	}
	assert.Equal(t, []string{"PRIMARY"}, got["id"])
	assert.Equal(t, []string{"uk_name_mobile"}, got["Name"])
	assert.ElementsMatch(t, []string{"uk_name_mobile", "idx_mobile"}, got["mobile"])
	assert.Equal(t, []string{""}, got["remark"])

	table, err := data.Convert()
	assert.NoError(t, err)
	assert.Equal(t, "id", table.PrimaryKey.Name)
	assert.Len(t, table.UniqueIndex["uk_name_mobile"], 2)
	assert.Len(t, table.NormalIndex["idx_mobile"], 1)
}

func TestFindColumnsTableWithoutIndex(t *testing.T) {
	db, mock, err := sqlmock.New()
	assert.NoError(t, err)
	defer db.Close()

	mock.ExpectQuery(regexp.QuoteMeta("from COLUMNS c")).WithArgs("db", "log").
		WillReturnRows(sqlmock.NewRows([]string{"COLUMN_NAME", "DATA_TYPE", "COLUMN_TYPE", "EXTRA", "COLUMN_COMMENT", "COLUMN_DEFAULT", "IS_NULLABLE", "ORDINAL_POSITION"}).
			AddRow("msg", "varchar", "varchar(64)", "", "", "", "NO", 1))
	mock.ExpectQuery(regexp.QuoteMeta("from  STATISTICS s")).WithArgs("db", "log").
		WillReturnRows(sqlmock.NewRows([]string{"COLUMN_NAME", "INDEX_NAME", "NON_UNIQUE", "SEQ_IN_INDEX"}))

	m := NewInformationSchemaModel(sqlx.NewSqlConnFromDB(db))
	data, err := m.FindColumns("db", "log")
	assert.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
	assert.Len(t, data.Columns, 1)
	assert.Nil(t, data.Columns[0].Index)
}
