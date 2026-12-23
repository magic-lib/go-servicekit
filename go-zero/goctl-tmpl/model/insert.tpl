func (m *default{{.upperStartCamelObject}}Model) insert(ctx context.Context, data *{{.upperStartCamelObject}}) (sql.Result,error) {
	{{if .withCache}}{{.keys}}
    ret, err := m.ExecCtx(ctx, func(ctx context.Context, conn sqlx.SqlConn) (result sql.Result, err error) {
		query := fmt.Sprintf("insert into %s (%s) values ({{.expression}})", m.table, {{.lowerStartCamelObject}}RowsExpectAutoSet)
        //ctx, span := tracer.StartSpan(ctx, "SQL", query)
	    //defer span.End()
		return conn.ExecCtx(ctx, query, {{.expressionValues}})
	}, {{.keyValues}}){{else}}query := fmt.Sprintf("insert into %s (%s) values ({{.expression}})", m.table, {{.lowerStartCamelObject}}RowsExpectAutoSet)
    //ctx, span := tracer.StartSpan(ctx, "SQL", query)
    //defer span.End()
	return m.conn.ExecCtx(ctx, query, {{.expressionValues}}){{end}}
}

func (m *default{{.upperStartCamelObject}}Model) Insert(ctx context.Context, data *{{.upperStartCamelObject}}, session ...sqlx.Session) (sql.Result,error) {
	//query := fmt.Sprintf("insert into %s (%s) values ({{.expression}})", m.table, {{.lowerStartCamelObject}}RowsExpectAutoSet)
    //ctx, span := tracer.StartSpan(ctx, "SQL", query)
    //defer span.End()

    insertSql, insertData, err := m.sqlBuilder.InsertSql(data)
    if err != nil {
        return nil, err
    }
    var oneSession sqlx.Session
    if len(session) > 0 && session[0] != nil {
        oneSession = session[0]
    } else {
        oneSession = m.conn
    }
    return oneSession.ExecCtx(ctx, insertSql, insertData...)
}

func (m *default{{.upperStartCamelObject}}Model) InsertList(ctx context.Context, dataList []*{{.upperStartCamelObject}}, session ...sqlx.Session) (sql.Result,error) {
	// 数据量过大时单条 SQL 会超出 max_allowed_packet 或占位符上限，按每批 300 条插入
	const batchSize = 300
	{{- $skipColumn := .data.PrimaryKey.Name.Source}}
	{{- range .data.Fields}}{{if ne .Name.Source $.data.PrimaryKey.Name.Source}}{{$skipColumn = .Name.Source}}{{break}}{{end}}{{end}}
	// 主键或唯一键冲突时把字段更新为自身，相当于跳过重复行，不影响其他行插入；
	// 优先取非主键字段：自增主键更新为自身时，若同一条 SQL 内有重复行，MySQL 会报错 1869
	const skipDuplicateSql = " ON DUPLICATE KEY UPDATE `{{$skipColumn}}`=`{{$skipColumn}}`"

	var oneSession sqlx.Session
	if len(session) > 0 && session[0] != nil {
		oneSession = session[0]
	}

	if len(dataList) <= batchSize {
		insertSql, insertData, err := m.sqlBuilder.InsertSql(dataList)
		if err != nil {
			return nil, err
		}
		if oneSession == nil {
			oneSession = m.conn
		}
		return oneSession.ExecCtx(ctx, insertSql+skipDuplicateSql, insertData...)
	}

	batchInsert := func(ctx context.Context, sessionTemp sqlx.Session) (sql.Result, error) {
		result := &{{.lowerStartCamelObject}}InsertListResult{}
		for start := 0; start < len(dataList); start += batchSize {
			end := start + batchSize
			if end > len(dataList) {
				end = len(dataList)
			}
			insertSql, insertData, err := m.sqlBuilder.InsertSql(dataList[start:end])
			if err != nil {
				return nil, fmt.Errorf("build insert sql for rows [%d, %d): %w", start, end, err)
			}
			ret, err := sessionTemp.ExecCtx(ctx, insertSql+skipDuplicateSql, insertData...)
			if err != nil {
				return nil, fmt.Errorf("insert rows [%d, %d): %w", start, end, err)
			}
			if err = result.add(ret, start == 0); err != nil {
				return nil, err
			}
		}
		return result, nil
	}

	if oneSession != nil {
		return batchInsert(ctx, oneSession)
	}

	// 未传入 session 时自动开启事务，保证分批插入整体原子性，与原来单条 SQL 插入行为一致
	var result sql.Result
	err := m.conn.TransactCtx(ctx, func(ctx context.Context, sessionTemp sqlx.Session) error {
		var err error
		result, err = batchInsert(ctx, sessionTemp)
		return err
	})
	if err != nil {
		return nil, err
	}
	return result, nil
}

// {{.lowerStartCamelObject}}InsertListResult 汇总分批插入结果：LastInsertId 取第一批（与单条多行插入一致），RowsAffected 累加
type {{.lowerStartCamelObject}}InsertListResult struct {
	lastInsertId int64
	rowsAffected int64
}

func (r *{{.lowerStartCamelObject}}InsertListResult) add(ret sql.Result, isFirst bool) error {
	if ret == nil {
		return fmt.Errorf("insert fail")
	}
	if isFirst {
		lastId, err := ret.LastInsertId()
		if err != nil {
			return fmt.Errorf("get last insert id: %w", err)
		}
		r.lastInsertId = lastId
	}
	affected, err := ret.RowsAffected()
	if err != nil {
		return fmt.Errorf("get rows affected: %w", err)
	}
	r.rowsAffected += affected
	return nil
}

func (r *{{.lowerStartCamelObject}}InsertListResult) LastInsertId() (int64, error) {
	return r.lastInsertId, nil
}

func (r *{{.lowerStartCamelObject}}InsertListResult) RowsAffected() (int64, error) {
	return r.rowsAffected, nil
}

func (m *default{{.upperStartCamelObject}}Model) InsertOrUpdate(ctx context.Context, data *{{.upperStartCamelObject}}, uniqFunc func(data *{{.upperStartCamelObject}}) sqlstatement.LogicCondition, updateFunc func(data *{{.upperStartCamelObject}}) error,session ...sqlx.Session) (*{{.upperStartCamelObject}}, error) {
	if uniqFunc == nil {
        return nil, fmt.Errorf("param uniqFunc empty")
    }

    whereCond := uniqFunc(data)

    var oneSession sqlx.Session
    if len(session) > 0 && session[0] != nil {
        oneSession = session[0]
    } else {
        oneSession = m.conn
    }

    m.insertLocker.Lock()
    defer m.insertLocker.Unlock()

    insertFunc := func(sessionTemp sqlx.Session) (*{{.upperStartCamelObject}}, error) {
        newData, err := m.Find{{.upperStartCamelObject}}(ctx, whereCond, sessionTemp)
        if err != nil {
            return nil, err
        }
        if newData == nil {
            ret, err := m.Insert(ctx, data, sessionTemp)
            if err != nil {
                return nil, err
            }
            if ret == nil {
                return nil, fmt.Errorf("insert fail")
            }
            lastId, err := ret.LastInsertId()
            if err != nil {
                return nil, err
            }
            data.{{.upperStartCamelPrimaryKey}}, _ = conv.Convert[{{.dataType}}](lastId)
            return data, nil
        }
        data.{{.upperStartCamelPrimaryKey}} = newData.{{.upperStartCamelPrimaryKey}}
        if updateFunc == nil {
            err = m.Update(ctx, data, sessionTemp)
            if err != nil {
                return nil, err
            }
            return newData, nil
        }

        err = m.UpdatePartialByFunc(ctx, newData.{{.upperStartCamelPrimaryKey}}, updateFunc, sessionTemp)
        if err != nil {
            return nil, err
        }
        newId := newData.{{.upperStartCamelPrimaryKey}}
        _ = updateFunc(newData)
        newData.{{.upperStartCamelPrimaryKey}} = newId //防止被方法里覆盖了
        return newData, nil
    }

    return insertFunc(oneSession)
}
